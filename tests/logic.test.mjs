import assert from "node:assert/strict";
import test from "node:test";
import { newReminder, readCategory, toEntries } from "../build/reminder-logic.js";
import { Session, describe } from "../build/reminder-session.js";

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

test("category survives a round trip", () => {
  for (const [i, o] of [["Work", "Work"], ["#Work", "Work"], [" Big\nFour ", "Big Four"], ["", ""], ["Café C#", "Café C#"]])
    assert.equal(readCategory(newReminder({ title: "x", date: MIN, category: i }).description), o);
});
test("an ordinary description is not a category", () => {
  for (const d of [undefined, "", "Room 3", "## Title", "# Title", "Text\n#Work"]) assert.equal(readCategory(d), "");
});
test("input is validated, seconds are kept for the rope", () => {
  assert.throws(() => newReminder({ title: "  ", date: MIN }));
  assert.throws(() => newReminder({ title: "x" }));
  assert.throws(() => newReminder({ title: "x", date: NaN }));
  assert.equal(newReminder({ title: "x", date: 5 * MIN + 12_000 }).date, 5 * MIN + 12_000);
});
test("recurring: next date, disabled ones hidden; snoozing moves the date", () => {
  const b = { title: "t", date: MIN, dateModified: 1 };
  const e = toEntries([{ ...b, id: "a", mode: "repeat" }, { ...b, id: "b", mode: "repeat", disabled: true },
    { ...b, id: "c", mode: "once", snoozeUntil: 50 * MIN }], () => 999 * MIN, 10 * MIN);
  assert.deepEqual(e.map((x) => [x.id, x.date]), [["c", 50 * MIN], ["a", 999 * MIN]]);
});
test("add, complete and restore without data loss", async () => {
  const f = fake();
  await f.run({ cmd: "add", title: "Backup", date: 7 * MIN, category: "Homelab" });
  let s = await f.run({ cmd: "done", id: "r1", done: true });
  assert.deepEqual([s.reminders[0].done, s.reminders[0].category, s.reminders[0].date], [true, "Homelab", 7 * MIN]);
  s = await f.run({ cmd: "done", id: "r1", done: false });
  assert.equal(s.reminders[0].done, false); assert.equal(s.syncing, false);
});
test("offline keeps the entry and shows the error", async () => {
  const f = fake({ offline: true });
  const s = await f.run({ cmd: "add", title: "x", date: MIN });
  assert.equal(s.reminders.length, 1); assert.equal(s.syncError, "offline"); assert.equal(s.syncing, false);
});
test("completing a series, unknown ID and unknown command change nothing", async () => {
  const f = fake(); f.rows.set("s", { id: "s", title: "t", date: MIN, mode: "repeat", dateModified: 1 });
  for (const c of [{ cmd: "done", id: "s", done: true }, { cmd: "done", id: "weg", done: true }, { cmd: "?" }]) {
    await f.run(c); assert.equal(f.sent.at(-2).type, "error");
  }
  assert.equal(f.rows.size, 1); assert.equal(f.rows.get("s").disabled, undefined);
});
test("snoozing keeps the original date and category", async () => {
  const f = fake();
  await f.run({ cmd: "add", title: "x", date: 7 * MIN, category: "Work" });
  const s = await f.run({ cmd: "snooze", id: "r1", until: 17 * MIN });
  assert.deepEqual([s.reminders[0].date, s.reminders[0].category], [17 * MIN, "Work"]);
  assert.equal(f.rows.get("r1").date, 7 * MIN);
  await f.run({ cmd: "snooze", id: "r1" }); assert.equal(f.rows.get("r1").snoozeUntil, 17 * MIN);
});
test("network errors name their cause", () => {
  assert.equal(describe(new TypeError("fetch failed", { cause: { code: "EHOSTUNREACH" } })), "fetch failed (EHOSTUNREACH)");
  assert.equal(describe(new Error("x")), "x"); assert.equal(describe("y"), "y");
});
