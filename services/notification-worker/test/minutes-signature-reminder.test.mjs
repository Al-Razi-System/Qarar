import assert from "node:assert/strict";
import test from "node:test";
import { runDispatchBatch, templateFor } from "../src/dispatcher.mjs";
import { renderTemplate } from "../src/templates.mjs";

test("maps the signature reminder to its own template", () => {
  assert.equal(templateFor({ event_type: "minutes.signature.reminder.due", payload: {} }), "minutes_signature_reminder");
});

test("the reminder names the meeting, how long it has waited, and where to sign", () => {
  const text = renderTemplate("minutes_signature_reminder", {
    recipient_name_ar: "د. أحمد", title_ar: "الاجتماع السادس لمجلس الجامعة", meeting_no: "MTG-2026-000002", governance_unit_name_ar: "مجلس الجامعة",
    scheduled_date: "2026-12-07", days_waiting: 2, signed_count: 5, total_count: 13, minutes_url: "https://devqarar.prideidea.com/admin/meetings/m1/minutes",
  });
  assert.match(text, /^\*قرار \| محضر بانتظار توقيعك\*/);
  assert.match(text, /مرحبًا د\. أحمد،/);
  assert.match(text, /\*الاجتماع:\* الاجتماع السادس لمجلس الجامعة/);
  assert.match(text, /\*بانتظار توقيعك منذ:\* يومان/);
  assert.match(text, /\*وقّع حتى الآن:\* 5 من 13/);
  assert.match(text, /\*صفحة المحضر:\* https:\/\/devqarar\.prideidea\.com\/admin\/meetings\/m1\/minutes/);
});

test("the reminder needs the meeting title and omits what it does not know", () => {
  assert.throws(() => renderTemplate("minutes_signature_reminder", { recipient_name_ar: "عضو" }), /عنوان الاجتماع/);
  const text = renderTemplate("minutes_signature_reminder", { title_ar: "اجتماع" });
  assert.doesNotMatch(text, /وقّع حتى الآن|بانتظار توقيعك منذ|صفحة المحضر/);
});

test("dispatch links the reminder to the minutes page and respects a disabled message", async () => {
  const calls = [];
  const client = (enabled) => ({
    claimEvents: async () => [{ id: "e1", lock_token: "t" }],
    getDispatchContext: async () => ({ event_type: "minutes.signature.reminder.due", payload: { meeting_id: "m 1", title_ar: "اجتماع" }, channel_enabled: true, event_enabled: enabled, recipient_active: true, mobile: "770000201", recipient_name_ar: "عضو" }),
    materializeDelivery: async (...args) => { calls.push(["send", ...args]); },
    skipDelivery: async (...args) => { calls.push(["skip", ...args]); },
    failEvent: async (...args) => { calls.push(["fail", ...args]); },
  });
  assert.deepEqual(await runDispatchBatch({ client: client(true), appBaseUrl: "https://devqarar.prideidea.com/x" }), [{ id: "e1", status: "queued" }]);
  assert.equal(calls[0][3], "minutes_signature_reminder");
  assert.equal(calls[0][5].minutes_url, "https://devqarar.prideidea.com/admin/meetings/m%201/minutes");
  assert.deepEqual(await runDispatchBatch({ client: client(false) }), [{ id: "e1", status: "disabled" }]);
  assert.deepEqual(calls[1].slice(0, 1).concat(calls[1].slice(3)), ["skip", "minutes_signature_reminder", "EVENT_DISABLED"]);
});
