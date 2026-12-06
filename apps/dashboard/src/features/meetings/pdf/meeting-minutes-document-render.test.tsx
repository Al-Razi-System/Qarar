// @vitest-environment node
import { writeFileSync } from "node:fs";
import { renderToBuffer } from "@react-pdf/renderer";
import { expect, it } from "vitest";
import type { MeetingDetail, MeetingMinutes } from "../model/meeting";
import { MeetingMinutesDocument } from "./meeting-minutes-document";

// Words whose letters Noto Kufi Arabic lost in react-pdf: initial ghain and khah, final yeh, marks.
const meeting = {
  id: "meeting-render", meeting_no: "MTG-2026-000075", title_ar: "اجتماع استثنائي لمناقشة موضوع طارئ",
  governance_unit_name_ar: "مجلس الامناء", scheduled_date: "2026-12-02", start_time: "05:55", end_time: "08:55",
  location_type: "physical", location_details: "منزل رئيس مجلس الامناء", session_sequence_no: 3, academic_year_start: 2026,
  quorum_continuation: { reason: "اجتماع لا يؤجّل" }, agenda_items: [],
} as unknown as MeetingDetail;
const minutes = {
  status: "approved", content_final: "انعقد المجلس في موعده وناقش الموضوع الطارئ.", approved_at: "2026-12-02T06:00:00Z",
  final_content_hash: "abc123", decisions: [],
  approvals: [{ id: "a1", name_ar: "خليل الوجيه", approval_status: "approved", signed_at: "2026-12-02T06:00:00Z", signature_strokes: [[[0, 0], [10, 10], [20, 4]]] }],
} as unknown as MeetingMinutes;
const attendance = [
  { name: "خليل الوجيه", status: "absent" }, { name: "أ.د/ صالح باحاج", status: "present" },
  { name: "د. رضوان الرباعي", status: "excused" }, { name: "أ/ محمد اللاعي", status: "absent" },
];

it("renders the minutes with the bundled Arabic fonts", async () => {
  const logo = `data:image/png;base64,${Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=", "base64").toString("base64")}`;
  const buffer = await renderToBuffer(MeetingMinutesDocument({ meeting, minutes, logo, attendance, quorum: { present: 3, eligible: 10, percentage: 30, met: false } }) as Parameters<typeof renderToBuffer>[0]);
  expect(buffer.subarray(0, 4).toString()).toBe("%PDF");
  if (process.env.QARAR_PDF_SAMPLE) writeFileSync(process.env.QARAR_PDF_SAMPLE, buffer);
}, 60_000);
