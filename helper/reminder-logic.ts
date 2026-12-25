// Reine Umrechnung zwischen Notesnook-Remindern und der Liste in der Menüleiste.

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
  mode: ReminderItem["mode"];
  done: boolean;
  doneAt: number;
};

/** Die Kategorie steht als "#Name" allein in der ersten Zeile der Beschreibung. */
export function readCategory(description?: string): string {
  const first = (description ?? "").split(/\r?\n/, 1)[0].trim();
  return /^#[^#\s]/.test(first) ? first.slice(1).trim() : "";
}

export function cleanCategory(input?: string): string {
  return (input ?? "").replace(/\s+/g, " ").trim().replace(/^[#\s]+/, "");
}

export function toEntry(r: ReminderItem, upcoming: (r: ReminderItem) => number, now = Date.now()): Entry {
  const base = r.mode === "repeat" ? upcoming(r) : r.date;
  return {
    id: r.id,
    title: r.title,
    category: readCategory(r.description),
    // Einmalige Reminder behalten die Schlummerzeit, damit sie auch verspätet noch erinnern.
    date: r.snoozeUntil && r.snoozeUntil > (r.mode === "repeat" ? now : base) ? r.snoozeUntil : base,
    mode: r.mode,
    done: !!r.disabled,
    doneAt: r.disabled ? r.dateModified : 0
  };
}

/** Abgeschaltete Serien sind nicht "erledigt" und bleiben deshalb draußen. */
export function toEntries(items: ReminderItem[], upcoming: (r: ReminderItem) => number, now = Date.now()): Entry[] {
  return items
    .filter((r) => !(r.mode === "repeat" && r.disabled))
    .map((r) => toEntry(r, upcoming, now))
    .sort((a, b) => a.date - b.date);
}

export function newReminder(input: { title?: unknown; date?: unknown; category?: unknown }) {
  const title = typeof input.title === "string" ? input.title.replace(/\s+/g, " ").trim() : "";
  if (!title) throw new Error("Der Titel fehlt.");
  if (typeof input.date !== "number" || !Number.isFinite(input.date) || input.date <= 0)
    throw new Error("Die Zeit fehlt.");
  const category = cleanCategory(typeof input.category === "string" ? input.category : "");
  return {
    title,
    date: Math.round(input.date),
    description: category ? `#${category}` : undefined,
    mode: "once" as const,
    // Auf dem iPhone spielt Notesnook nur bei "urgent" einen Ton ab.
    priority: "urgent" as const,
    disabled: false
  };
}
