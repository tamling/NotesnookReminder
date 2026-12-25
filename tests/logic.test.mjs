import assert from "node:assert/strict";
import test from "node:test";
import { newReminder, readCategory, toEntries } from "../build/reminder-logic.js";
import { Session } from "../build/reminder-session.js";

const MIN = 60_000;
function fake({ offline = false } = {}) {
  const rows = new Map(); const sent = []; let n = 0;
  const store = {
    all: async () => [...rows.values()], get: async (id) => rows.get(id),
    save: async (i) => { const id = i.id ?? `r${++n}`; rows.set(id, { ...rows.get(id), ...i, id, dateModified: 5 }); },
    upcoming: () => 999 * MIN, lastSynced: async () => 0,
    sync: async () => { if (offline) throw new Error("offline"); }
  };
  const s = new Session(store, (m) => sent.push(m));
  return { rows, sent, run: async (c) => { await Promise.all(await s.handle(c)); return sent.at(-1); } };
}

test("Kategorie wird geschrieben und wieder gelesen", () => {
  for (const [i, o] of [["Uni", "Uni"], ["#Uni", "Uni"], [" Big\nFour ", "Big Four"], ["", ""], ["Übung C#", "Übung C#"]])
    assert.equal(readCategory(newReminder({ title: "x", date: MIN, category: i }).description), o);
});
test("normale Beschreibung ist keine Kategorie", () => {
  for (const d of [undefined, "", "Raum 3", "## Titel", "# Titel", "Text\n#Uni"]) assert.equal(readCategory(d), "");
});
test("Eingaben werden geprüft, Sekunden bleiben für die Schnur erhalten", () => {
  assert.throws(() => newReminder({ title: "  ", date: MIN }));
  assert.throws(() => newReminder({ title: "x" }));
  assert.throws(() => newReminder({ title: "x", date: NaN }));
  assert.equal(newReminder({ title: "x", date: 5 * MIN + 12_000 }).date, 5 * MIN + 12_000);
});
test("Serien: nächster Termin, abgeschaltete fehlen; Schlummern verschiebt", () => {
  const b = { title: "t", date: MIN, dateModified: 1 };
  const e = toEntries([{ ...b, id: "a", mode: "repeat" }, { ...b, id: "b", mode: "repeat", disabled: true },
    { ...b, id: "c", mode: "once", snoozeUntil: 50 * MIN }], () => 999 * MIN, 10 * MIN);
  assert.deepEqual(e.map((x) => [x.id, x.date]), [["c", 50 * MIN], ["a", 999 * MIN]]);
});
test("anlegen, abhaken, zurückholen ohne Datenverlust", async () => {
  const f = fake();
  await f.run({ cmd: "add", title: "Backup", date: 7 * MIN, category: "Homelab" });
  let s = await f.run({ cmd: "done", id: "r1", done: true });
  assert.deepEqual([s.reminders[0].done, s.reminders[0].category, s.reminders[0].date], [true, "Homelab", 7 * MIN]);
  s = await f.run({ cmd: "done", id: "r1", done: false });
  assert.equal(s.reminders[0].done, false); assert.equal(s.syncing, false);
});
test("offline bleibt der Eintrag erhalten und der Fehler sichtbar", async () => {
  const f = fake({ offline: true });
  const s = await f.run({ cmd: "add", title: "x", date: MIN });
  assert.equal(s.reminders.length, 1); assert.equal(s.syncError, "offline"); assert.equal(s.syncing, false);
});
test("Serie abhaken, unbekannte ID und unbekannter Befehl ändern nichts", async () => {
  const f = fake(); f.rows.set("s", { id: "s", title: "t", date: MIN, mode: "repeat", dateModified: 1 });
  for (const c of [{ cmd: "done", id: "s", done: true }, { cmd: "done", id: "weg", done: true }, { cmd: "?" }]) {
    await f.run(c); assert.equal(f.sent.at(-2).type, "error");
  }
  assert.equal(f.rows.size, 1); assert.equal(f.rows.get("s").disabled, undefined);
});
test("schlummern behält Termin und Kategorie, Ablauf bleibt sichtbar", async () => {
  const f = fake();
  await f.run({ cmd: "add", title: "x", date: 7 * MIN, category: "Uni" });
  const s = await f.run({ cmd: "snooze", id: "r1", until: 17 * MIN });
  assert.deepEqual([s.reminders[0].date, s.reminders[0].category], [17 * MIN, "Uni"]);
  assert.equal(f.rows.get("r1").date, 7 * MIN);
  await f.run({ cmd: "snooze", id: "r1" }); assert.equal(f.rows.get("r1").snoozeUntil, 17 * MIN);
});
