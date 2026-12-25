// Pure conversion between Notesnook reminders and the menu bar list.

export type ReminderItem = {
  id: string;
  title: string;
  description?: string;
  date: number;
  mode: "repeat" | "once" | "permanent";
  disabled?: boolean;
  snoozeUntil?: number;
  dateModified: number;
};

export type Entry = {
  id: string;
  title: string;
  category: string;
  date: number;
  /** "none": a task without a time. */
  mode: ReminderItem["mode"] | "none";
  done: boolean;
  doneAt: number;
  /** A note in the notebook, not a reminder of its own. */
  note: boolean;
};

/** The category is stored as "#Name" alone on the first line of the description. */
export function readCategory(description?: string): string {
  const first = (description ?? "").split(/\r?\n/, 1)[0].trim();
  return /^#[^#\s]/.test(first) ? first.slice(1).trim() : "";
}

export function cleanCategory(input?: string): string {
  return (input ?? "").replace(/\s+/g, " ").trim().replace(/^[#\s]+/, "");
}

/** Replaces only the category line and keeps the rest of the description. */
export function writeCategory(description: string | undefined, category: string): string {
  const lines = (description ?? "").split(/\r?\n/);
  if (readCategory(description)) lines.shift();
  const rest = lines.join("\n");
  return [category && `#${category}`, rest].filter(Boolean).join("\n");
}

export function toEntry(r: ReminderItem, upcoming: (r: ReminderItem) => number, now = Date.now()): Entry {
  const base = r.mode === "repeat" ? upcoming(r) : r.date;
  return {
    id: r.id,
    title: r.title,
    category: readCategory(r.description),
    // One-time reminders keep the snooze time so they can still fire late.
    date: r.snoozeUntil && r.snoozeUntil > (r.mode === "repeat" ? now : base) ? r.snoozeUntil : base,
    mode: r.mode,
    done: !!r.disabled,
    doneAt: r.disabled ? r.dateModified : 0,
    note: false
  };
}

/** Disabled recurring reminders are not "done", so they are left out. */
export function toEntries(items: ReminderItem[], upcoming: (r: ReminderItem) => number, now = Date.now()): Entry[] {
  return items
    .filter((r) => !(r.mode === "repeat" && r.disabled))
    .map((r) => toEntry(r, upcoming, now))
    .sort((a, b) => a.date - b.date);
}

export function cleanTitle(input: unknown): string {
  const title = typeof input === "string" ? input.replace(/\s+/g, " ").trim() : "";
  if (!title) throw new Error("The title is missing.");
  return title;
}

export function newReminder(input: { title?: unknown; date?: unknown; category?: unknown }) {
  const title = cleanTitle(input.title);
  if (typeof input.date !== "number" || !Number.isFinite(input.date) || input.date <= 0)
    throw new Error("The time is missing.");
  const category = cleanCategory(typeof input.category === "string" ? input.category : "");
  return {
    title,
    date: Math.round(input.date),
    description: category ? `#${category}` : undefined,
    mode: "once" as const,
    // On iPhone, Notesnook only plays a sound for "urgent".
    priority: "urgent" as const,
    disabled: false
  };
}
