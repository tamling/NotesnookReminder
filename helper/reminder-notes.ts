// Notes in the notebook REMINDER are tasks. Their time comes from a linked Notesnook reminder,
// their category from the first tag. A checked line "Done" at the top of the note marks them as done.
import { toEntry, type Entry, type ReminderItem } from "./reminder-logic.js";

export const NOTEBOOK = "REMINDER";

export type NoteItem = {
  id: string;
  title: string;
  category: string;
  dateEdited: number;
  /** undefined: the note is locked or has a sync conflict and must not be changed. */
  html?: string;
  reminders: ReminderItem[];
};

const DONE_LINE = '<ul class="simple-checklist"><li class="checked simple-checklist--item"><p>Done</p></li></ul>';
// The editor adds attributes of its own, so allow any.
const DONE = /<ul[^>]*\bclass="[^"]*checklist[^"]*"[^>]*>\s*<li([^>]*)>\s*<p[^>]*>\s*Done\s*<\/p>\s*<\/li>\s*<\/ul>/;

export function isDone(html?: string): boolean {
  const match = DONE.exec(html ?? "");
  return !!match && /\bclass="(?:[^"]*\s)?checked[\s"]/.test(match[1]);
}

/** Adds or removes only the "Done" line. The rest of the note stays as it is, character for character. */
export function markDone(html: string, done: boolean): string {
  const rest = html.replace(DONE, "");
  return done ? DONE_LINE + (rest || "<p></p>") : rest || "<p></p>";
}

/** The next active reminder, else the last one that has passed. */
export function currentReminder(items: ReminderItem[], upcoming: (r: ReminderItem) => number, now = Date.now()) {
  const active = items
    .filter((r) => !r.disabled)
    .map((item) => ({ item, date: toEntry(item, upcoming, now).date }))
    .sort((a, b) => a.date - b.date);
  return (active.find((r) => r.date > now) ?? active.at(-1))?.item;
}

export function noteEntry(note: NoteItem, upcoming: (r: ReminderItem) => number, now = Date.now()): Entry {
  const done = isDone(note.html);
  const reminder = currentReminder(note.reminders, upcoming, now);
  const time = reminder && toEntry(reminder, upcoming, now);
  return {
    id: note.id,
    title: note.title,
    category: note.category,
    date: time?.date ?? 0,
    mode: time?.mode ?? "none",
    done,
    doneAt: done ? note.dateEdited : 0,
    note: true
  };
}
