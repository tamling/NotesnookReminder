// Handles commands from the app. Writes locally first and syncs afterwards
// in the background, so adding and completing also work offline.
import { cleanCategory, cleanTitle, newReminder, toEntries, type ReminderItem } from "./reminder-logic.js";
import { currentReminder, markDone, noteEntry, NO_NOTEBOOK, type NotebookItem, type NoteItem } from "./reminder-notes.js";

export type Store = {
  all(): Promise<ReminderItem[]>;
  get(id: string): Promise<ReminderItem | undefined>;
  save(item: Partial<ReminderItem> & Record<string, unknown>): Promise<string>;
  upcoming(item: ReminderItem): number;
  notebooks(): Promise<{ all: NotebookItem[]; current?: string }>;
  /** Takes a notebook ID or "none". */
  chooseNotebook(id: string): void;
  /** The notes in the notebook, or undefined if there is no such notebook. */
  notes(): Promise<NoteItem[] | undefined>;
  addNote(title: string, category: string): Promise<string>;
  writeNote(id: string, html: string): Promise<void>;
  link(noteId: string, reminderId: string): Promise<void>;
  sync(reason: string): Promise<void>;
  lastSynced(): Promise<number>;
};
export type Command = { cmd?: unknown; [key: string]: unknown };

/** "fetch failed" alone says nothing, so add the network error behind it. */
export function describe(e: unknown): string {
  if (!(e instanceof Error)) return String(e);
  const cause = e.cause as { code?: string; message?: string } | undefined;
  const detail = cause?.code ?? cause?.message;
  return detail && !e.message.includes(detail) ? `${e.message} (${detail})` : e.message;
}

export class Session {
  private syncing = 0;
  private syncError = "";

  constructor(private readonly store: Store, private readonly send: (message: object) => void) {}

  async publish() {
    const upcoming = (r: ReminderItem) => this.store.upcoming(r);
    const notes = (await this.store.notes()) ?? [];
    // A reminder that belongs to a listed note is shown there, not twice.
    const linked = new Set(notes.flatMap((n) => n.reminders.map((r) => r.id)));
    const own = (await this.store.all()).filter((r) => !linked.has(r.id));
    const tasks = notes.sort((a, b) => b.dateEdited - a.dateEdited).map((n) => noteEntry(n, upcoming));
    const { all, current } = await this.store.notebooks();
    this.send({
      type: "state",
      notebooks: all,
      notebook: current ?? NO_NOTEBOOK,
      reminders: [...tasks, ...toEntries(own, upcoming)].sort((a, b) => a.date - b.date),
      syncing: this.syncing > 0,
      syncError: this.syncError,
      lastSynced: (await this.store.lastSynced()) || 0
    });
  }

  async sync(reason: string) {
    this.syncing++;
    try {
      await this.publish();
      await this.store.sync(reason);
      this.syncError = "";
    } catch (e) {
      this.syncError = describe(e);
    } finally {
      this.syncing--;
    }
    await this.publish();
  }

  private async note(id: unknown) {
    return (await this.store.notes())?.find((n) => n.id === id);
  }

  private async add(command: Command) {
    const { title, date, category } = command;
    // Timers from the rope stay plain reminders and do not fill up the notebook.
    if (command.timer === true || !(await this.store.notes())) {
      await this.store.save(newReminder({ title, date, category }));
      return;
    }
    // Check the input before anything is written.
    const reminder = date === undefined ? undefined : newReminder({ title, date });
    const id = await this.store.addNote(cleanTitle(title), cleanCategory(typeof category === "string" ? category : ""));
    if (reminder) await this.store.link(id, await this.store.save(reminder));
  }

  private async completeNote(note: NoteItem, done: boolean) {
    if (note.html === undefined) throw new Error("This note is locked or has a sync conflict. Change it in Notesnook.");
    await this.store.writeNote(note.id, markDone(note.html, done));
    // Its reminders must not ring any more, and come back when it is restored.
    for (const r of note.reminders) {
      const rings = r.mode === "repeat" || r.date > Date.now() || (r.snoozeUntil ?? 0) > Date.now();
      if (done ? !r.disabled : r.disabled && rings) await this.store.save({ id: r.id, disabled: done });
    }
  }

  /** Returns the running sync so tests can wait for it. */
  async handle(command: Command): Promise<Promise<void>[]> {
    try {
      switch (command.cmd) {
        case "sync":
          break;
        case "notebook": {
          const { all } = await this.store.notebooks();
          if (command.id !== NO_NOTEBOOK && !all.some((n) => n.id === command.id))
            throw new Error("This notebook no longer exists.");
          this.store.chooseNotebook(String(command.id));
          break;
        }
        case "add":
          await this.add(command);
          break;
        case "done": {
          const note = await this.note(command.id);
          if (note) {
            await this.completeNote(note, command.done === true);
            break;
          }
          const item = await this.store.get(String(command.id));
          if (!item) throw new Error("This reminder no longer exists.");
          if (item.mode === "repeat") throw new Error("Recurring reminders cannot be marked as done.");
          await this.store.save({ id: item.id, disabled: command.done === true });
          break;
        }
        case "time": {
          const note = await this.note(command.id);
          if (!note) throw new Error("This note no longer exists.");
          const { title, date, mode, priority } = newReminder({ title: note.title, date: command.date });
          const current = currentReminder(note.reminders, (r) => this.store.upcoming(r));
          if (current?.mode === "once") {
            await this.store.save({ id: current.id, date, snoozeUntil: 0, disabled: false });
          } else {
            await this.store.link(note.id, await this.store.save({ title, date, mode, priority, disabled: false }));
          }
          break;
        }
        case "snooze": {
          const note = await this.note(command.id);
          const item = note
            ? currentReminder(note.reminders, (r) => this.store.upcoming(r))
            : await this.store.get(String(command.id));
          if (!item) throw new Error("This reminder no longer exists.");
          if (typeof command.until !== "number" || !Number.isFinite(command.until)) throw new Error("The time is missing.");
          await this.store.save({ id: item.id, snoozeUntil: command.until });
          break;
        }
        default:
          throw new Error(`Unknown command: ${String(command.cmd)}`);
      }
    } catch (e) {
      this.send({ type: "error", message: e instanceof Error ? e.message : String(e) });
      await this.publish();
      return [];
    }
    return [this.sync(String(command.cmd))];
  }
}
