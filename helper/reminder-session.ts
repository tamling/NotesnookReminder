// Handles commands from the app. Writes locally first and syncs afterwards
// in the background, so adding and completing also work offline.
import { newReminder, toEntries, type ReminderItem } from "./reminder-logic.js";

export type Store = {
  all(): Promise<ReminderItem[]>;
  get(id: string): Promise<ReminderItem | undefined>;
  save(item: Partial<ReminderItem> & Record<string, unknown>): Promise<unknown>;
  upcoming(item: ReminderItem): number;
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
    this.send({
      type: "state",
      reminders: toEntries(await this.store.all(), (r) => this.store.upcoming(r)),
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

  /** Returns the running sync so tests can wait for it. */
  async handle(command: Command): Promise<Promise<void>[]> {
    try {
      switch (command.cmd) {
        case "sync":
          break;
        case "add":
          await this.store.save(newReminder({ title: command.title, date: command.date, category: command.category }));
          break;
        case "done": {
          const item = await this.store.get(String(command.id));
          if (!item) throw new Error("This reminder no longer exists.");
          if (item.mode === "repeat") throw new Error("Recurring reminders cannot be marked as done.");
          await this.store.save({ id: item.id, disabled: command.done === true });
          break;
        }
        case "snooze": {
          const item = await this.store.get(String(command.id));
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
