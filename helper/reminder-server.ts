#!/usr/bin/env node
// Runs as long as the menu bar app does: one JSON line per command on stdin,
// one JSON line per response on stdout.
import { createInterface } from "node:readline";
import { existsSync, readFileSync, realpathSync, rmSync, rmdirSync, writeFileSync } from "node:fs";
import path from "node:path";
import { EVENTS, getUpcomingReminderTime } from "@notesnook/core";
import { openDatabase } from "./db.js";
import { APP_DIR, ensureAppDir } from "./paths.js";
import { acquireProfileLock } from "./profile-lock.js";
import { SerialQueue } from "./serial-queue.js";
import { NotesnookSync } from "./sync.js";
import type { ReminderItem } from "./reminder-logic.js";
import { pickNotebook } from "./reminder-notes.js";
import { Coalescer, Session, type Command, type Store } from "./reminder-session.js";

// Only a fallback: the server announces changes at once while the connection is open.
const SYNC_EVERY_MS = 60_000;
const PID_FILE = path.join(APP_DIR, "reminder.pid");
const send = (message: object) => process.stdout.write(`${JSON.stringify(message)}\n`);

/** Clears the lock only if it was left behind by a crashed process of our own. */
function lockProfile() {
  if (existsSync(PID_FILE)) {
    const pid = Number(readFileSync(PID_FILE, "utf-8"));
    let alive = false;
    try {
      process.kill(pid, 0);
      alive = true;
    } catch (e) {
      alive = (e as NodeJS.ErrnoException).code === "EPERM";
    }
    if (!alive) {
      const lock = `${realpathSync(APP_DIR)}.lock`;
      if (existsSync(lock)) rmdirSync(lock);
      rmSync(PID_FILE, { force: true });
    }
  }
  const release = acquireProfileLock(APP_DIR);
  writeFileSync(PID_FILE, String(process.pid), { mode: 0o600 });
  process.once("exit", () => {
    rmSync(PID_FILE, { force: true });
    release();
  });
}

async function main() {
  ensureAppDir();
  lockProfile();
  const { db, close } = await openDatabase();
  if (!(await db.user.getUser())) {
    await close();
    send({ type: "login" });
    return;
  }

  const syncer = new NotesnookSync(db, true);
  // One "yes" is enough for the core to keep the connection open after a sync.
  db.eventManager.subscribe(EVENTS.syncCheckStatus, (type: string) => ({ type, result: true }));
  // The app remembers the choice and passes it on at the start.
  let chosen = process.env.NOTESNOOK_REMINDER_NOTEBOOK ?? "";
  const listNotebooks = async () =>
    (await db.notebooks.all.items())
      .map(({ id, title }) => ({ id, title }))
      .sort((a, b) => a.title.localeCompare(b.title));
  const findNotebook = async () => pickNotebook(await listNotebooks(), chosen);
  const addTag = async (note: string, title: string) => {
    const tag = (await db.tags.find(title))?.id ?? (await db.tags.add({ title }));
    if (tag) await db.relations.add({ type: "tag", id: tag }, { type: "note", id: note });
  };
  const store: Store = {
    all: () => db.reminders.all.items() as unknown as ReturnType<Store["all"]>,
    get: (id) => db.reminders.reminder(id) as unknown as ReturnType<Store["get"]>,
    save: async (item) => {
      const id = await db.reminders.add(item as unknown as Parameters<typeof db.reminders.add>[0]);
      if (!id) throw new Error("The reminder could not be saved.");
      return id;
    },
    notebooks: async () => {
      const all = await listNotebooks();
      return { all, current: pickNotebook(all, chosen) };
    },
    chooseNotebook: (id) => {
      chosen = id;
    },
    notes: async () => {
      const notebook = await findNotebook();
      if (!notebook) return undefined;
      const notes = await db.relations.from({ type: "notebook", id: notebook }, "note").resolve();
      return Promise.all(
        notes
          .filter((n) => (n.type as string) === "note" && !n.archived)
          .map(async (n) => {
            const [content, tags, reminders] = await Promise.all([
              db.content.findByNoteId(n.id),
              db.relations.to({ type: "note", id: n.id }, "tag").resolve(),
              db.relations.from({ type: "note", id: n.id }, "reminder").resolve()
            ]);
            const blocked = content && (content.locked || content.conflicted || typeof content.data !== "string");
            return {
              id: n.id,
              title: n.title,
              category: tags[0]?.title ?? "",
              dateEdited: n.dateEdited,
              html: blocked ? undefined : ((content?.data as string | undefined) ?? ""),
              reminders: reminders as unknown as ReminderItem[]
            };
          })
      );
    },
    addNote: async (title, category) => {
      const notebook = await findNotebook();
      if (!notebook) throw new Error("The notebook no longer exists.");
      const id = await db.notes.add({ title, content: { type: "tiptap", data: "<p></p>" } });
      await db.notes.addToNotebook(notebook, id);
      if (category) await addTag(id, category);
      return id;
    },
    writeNote: async (id, html) => {
      await db.notes.add({ id, content: { type: "tiptap", data: html } });
    },
    renameNote: async (id, title) => {
      await db.notes.add({ id, title });
    },
    replaceTag: async (id, from, to) => {
      const old = from && (await db.tags.find(from));
      if (old) await db.relations.unlink({ type: "tag", id: old.id }, { type: "note", id });
      if (to) await addTag(id, to);
    },
    removeReminder: (id) => db.reminders.remove(id),
    link: (note, reminder) => db.relations.add({ type: "note", id: note }, { type: "reminder", id: reminder }),
    upcoming: (item) => getUpcomingReminderTime(item as unknown as Parameters<typeof getUpcomingReminderTime>[0]),
    sync: (reason) => syncer.sync(reason),
    disconnect: () => db.syncer.stop().catch(() => {}),
    lastSynced: () => db.lastSynced()
  };
  const session = new Session(store, send);
  const queue = new SerialQueue();
  const remote = new Coalescer(() => session.sync("remote"));
  // full: another device has pushed something. Local changes are synced by the session itself.
  db.eventManager.subscribe(EVENTS.databaseSyncRequested, (full: boolean) => {
    if (full) void remote.signal();
  });

  const stop = async () => {
    // Pending changes are already in the local database and are pushed on the next start.
    setTimeout(() => process.exit(0), 3000).unref();
    await close().catch(() => {});
    process.exit(0);
  };
  process.once("SIGTERM", stop);
  process.once("SIGINT", stop);

  const input = createInterface({ input: process.stdin });
  input.on("line", (line) => {
    let command: Command;
    try {
      command = JSON.parse(line);
    } catch {
      return send({ type: "error", message: "Invalid command." });
    }
    queue.run(() => session.handle(command)).catch((e) => send({ type: "error", message: String(e) }));
  });
  input.on("close", stop);

  session.sync("startup").catch((e) => send({ type: "error", message: String(e) }));
  setInterval(() => void session.sync("timer").catch(() => {}), SYNC_EVERY_MS);
}

main().catch((e) => {
  send({ type: "fatal", message: e instanceof Error ? e.message : String(e) });
  process.exit(1);
});
