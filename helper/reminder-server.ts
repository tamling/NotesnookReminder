#!/usr/bin/env node
// Läuft, solange die Menüleisten-App läuft: Eine JSON-Zeile pro Befehl auf stdin,
// eine JSON-Zeile pro Antwort auf stdout.
import { createInterface } from "node:readline";
import { existsSync, readFileSync, realpathSync, rmSync, rmdirSync, writeFileSync } from "node:fs";
import path from "node:path";
import { getUpcomingReminderTime } from "@notesnook/core";
import { openDatabase } from "./db.js";
import { APP_DIR, ensureAppDir } from "./paths.js";
import { acquireProfileLock } from "./profile-lock.js";
import { SerialQueue } from "./serial-queue.js";
import { NotesnookSync } from "./sync.js";
import { Session, type Command, type Store } from "./reminder-session.js";

const SYNC_EVERY_MS = 2 * 60_000;
const PID_FILE = path.join(APP_DIR, "reminder.pid");
const send = (message: object) => process.stdout.write(`${JSON.stringify(message)}\n`);

/** Räumt die Sperre nur weg, wenn sie von einem abgestürzten eigenen Prozess stammt. */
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
  const store: Store = {
    all: () => db.reminders.all.items() as unknown as ReturnType<Store["all"]>,
    get: (id) => db.reminders.reminder(id) as unknown as ReturnType<Store["get"]>,
    save: (item) => db.reminders.add(item as unknown as Parameters<typeof db.reminders.add>[0]),
    upcoming: (item) => getUpcomingReminderTime(item as unknown as Parameters<typeof getUpcomingReminderTime>[0]),
    sync: (reason) => syncer.sync(reason),
    lastSynced: () => db.lastSynced()
  };
  const session = new Session(store, send);
  const queue = new SerialQueue();

  const stop = async () => {
    // Offene Änderungen liegen schon in der lokalen Datenbank und gehen beim nächsten Start raus.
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
      return send({ type: "error", message: "Ungültiger Befehl." });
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
