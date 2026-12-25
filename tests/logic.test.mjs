import assert from "node:assert/strict";
import test from "node:test";
import { newReminder, readCategory, toEntries, writeCategory } from "../build/reminder-logic.js";
import { isDone, markDone, pickNotebook } from "../build/reminder-notes.js";
import { Coalescer, Session, describe } from "../build/reminder-session.js";

const MIN = 60_000;
function fake({ offline = false, notebook = false } = {}) {
  const notes = new Map(), links = []; let chosen;
  const rows = new Map(); const sent = []; let n = 0;
  const store = {
    all: async () => [...rows.values()], get: async (id) => rows.get(id),
    save: async (i) => { const id = i.id ?? `r${++n}`; rows.set(id, { ...rows.get(id), ...i, id, dateModified: 5 }); return id; },
    notebooks: async () => ({ all: [{ id: "nb1", title: "REMINDER" }, { id: "nb2", title: "Work" }], current: chosen }), chooseNotebook: (id) => { chosen = id; },
    notes: async () => notebook ? [...notes.values()].map((x) => ({ ...x, reminders: links.filter((l) => l[0] === x.id).map((l) => rows.get(l[1])) })) : undefined,
    addNote: async (title, category) => { const id = `note${notes.size + 1}`; notes.set(id, { id, title, category, dateEdited: 1, html: "" }); return id; },
    writeNote: async (id, html) => { notes.get(id).html = html; }, link: async (a, b) => { links.push([a, b]); },
    renameNote: async (id, title) => { notes.get(id).title = title; }, replaceTag: async (id, from, to) => { notes.get(id).category = to; },
    removeReminder: async (id) => { rows.delete(id); links.splice(links.findIndex((l) => l[1] === id), 1); },
    upcoming: () => 999 * MIN, lastSynced: async () => 0,
    disconnect: async () => {}, sync: async () => { if (offline) throw new Error("offline"); }
  };
  const s = new Session(store, (m) => sent.push(m));
  return { rows, notes, sent, run: async (c) => { await Promise.all(await s.handle(c)); return sent.at(-1); } };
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
test("Done line: added and removed without touching the note", () => {
  const html = '<p data-block-id="a">Hi &amp; bye</p><ul class="simple-checklist"><li class="simple-checklist--item"><p>own item</p></li></ul>';
  const done = markDone(html, true);
  assert.ok(isDone(done)); assert.ok(done.endsWith(html)); assert.equal(markDone(done, false), html); assert.equal(markDone(done, true), done);
  assert.equal(isDone(html), false); assert.equal(isDone(undefined), false); assert.equal(markDone("", false), "<p></p>");
  const edited = '<ul data-block-id="x" class="simple-checklist"><li class="checked simple-checklist--item"><p data-block-id="y" data-spacing="double">Done</p></li></ul><p>z</p>';
  assert.ok(isDone(edited)); assert.equal(markDone(edited, false), "<p>z</p>"); assert.equal(isDone(edited.replace("checked ", "")), false);
  assert.equal(isDone('<ul class="simple-checklist"><li class="checked simple-checklist--item"><p>Done soon</p></li></ul>'), false);
});
test("notebook: add, set time, snooze, complete, restore", async () => {
  const f = fake({ notebook: true }), later = Date.now() + 60 * MIN;
  let s = await f.run({ cmd: "add", title: "GRC", category: "Work" });
  assert.deepEqual([s.reminders.length, s.reminders[0].mode, s.reminders[0].category, s.reminders[0].note], [1, "none", "Work", true]);
  s = await f.run({ cmd: "edit", id: "note1", date: later });
  assert.deepEqual([s.reminders.length, s.reminders[0].id, s.reminders[0].date], [1, "note1", later]);
  s = await f.run({ cmd: "edit", id: "note1", date: later + MIN }); assert.equal(f.rows.size, 1);
  s = await f.run({ cmd: "snooze", id: "note1", until: later + 9 * MIN }); assert.equal(s.reminders[0].date, later + 9 * MIN);
  s = await f.run({ cmd: "done", id: "note1", done: true });
  assert.equal(s.reminders[0].done, true); assert.equal(f.rows.get("r1").disabled, true);
  s = await f.run({ cmd: "done", id: "note1", done: false });
  assert.equal(s.reminders[0].done, false); assert.equal(f.rows.get("r1").disabled, false);
  s = await f.run({ cmd: "add", title: "Timer", date: later, timer: true });
  assert.equal(f.notes.size, 1); assert.equal(s.reminders.length, 2);
  await f.run({ cmd: "add", title: "x", date: "bad" }); assert.equal(f.notes.size, 1);
});
test("locked notes stay untouched", async () => {
  const f = fake({ notebook: true }); f.notes.set("l", { id: "l", title: "t", category: "", dateEdited: 1, html: undefined });
  await f.run({ cmd: "done", id: "l", done: true });
  assert.equal(f.sent.at(-2).type, "error"); assert.equal(f.notes.get("l").html, undefined);
});
test("choosing the notebook", async () => {
  const all = [{ id: "a", title: "Work" }, { id: "b", title: " Reminder " }];
  assert.equal(pickNotebook(all, ""), "b"); assert.equal(pickNotebook(all, "a"), "a");
  assert.equal(pickNotebook(all, "none"), undefined); assert.equal(pickNotebook(all, "gone"), undefined); assert.equal(pickNotebook([], ""), undefined);
  const f = fake(); const s = await f.run({ cmd: "notebook", id: "nb2" });
  assert.deepEqual([s.notebook, s.notebooks.length], ["nb2", 2]);
  await f.run({ cmd: "notebook", id: "x" }); assert.equal(f.sent.at(-2).type, "error"); assert.equal(f.sent.at(-1).notebook, "nb2");
});
test("editing a note", async () => {
  const f = fake({ notebook: true }), later = Date.now() + 60 * MIN;
  await f.run({ cmd: "add", title: "Old", category: "A", date: later });
  let s = await f.run({ cmd: "edit", id: "note1", title: " New  title ", category: "B" });
  assert.deepEqual([s.reminders[0].title, s.reminders[0].category, s.reminders[0].date], ["New title", "B", later]);
  assert.equal(f.rows.get("r1").title, "New title");
  s = await f.run({ cmd: "edit", id: "note1", date: null }); assert.equal(s.reminders[0].mode, "none"); assert.equal(f.rows.size, 0);
  await f.run({ cmd: "edit", id: "note1", title: "  " }); assert.equal(f.notes.get("note1").title, "New title");
});
test("editing a reminder keeps its description", async () => {
  const f = fake(), later = Date.now() + 60 * MIN;
  f.rows.set("x", { id: "x", title: "t", description: "#Old\nRoom 3", date: MIN, snoozeUntil: 2 * MIN, mode: "once", dateModified: 1 });
  const s = await f.run({ cmd: "edit", id: "x", title: "u", category: "New", date: later });
  assert.deepEqual([s.reminders[0].title, s.reminders[0].category, s.reminders[0].date], ["u", "New", later]);
  assert.equal(f.rows.get("x").description, "#New\nRoom 3");
  assert.equal(writeCategory("Room 3", ""), "Room 3"); assert.equal(writeCategory("#A", ""), ""); assert.equal(writeCategory(undefined, "B"), "#B");
  await f.run({ cmd: "edit", id: "gone", title: "u" }); assert.equal(f.sent.at(-2).type, "error");
});
test("signals from the server are bundled, none gets lost", async () => {
  let runs = 0, c;
  c = new Coalescer(async () => { runs++; if (runs === 1) { c.signal(); c.signal(); } if (runs === 2) throw new Error("offline"); }, 1);
  c.signal(); c.signal(); await c.signal(); assert.equal(runs, 2);
  await c.signal(); assert.equal(runs, 3);
});
