import { describe, expect, it } from "vitest";
import { renderMeetingInvitationSvg } from "./meeting-invitation";

const RLE = "‫"; const PDF = "‬";

describe("official invitation image", () => {
  it("embeds every right-to-left text that may mix Latin words, so the words keep their reading order", () => {
    const svg = renderMeetingInvitationSvg({
      meeting_no: "MTG-2026-000033", title_ar: "اجتماع Playwright الشامل", governance_unit_name_ar: "مجلس كلية IT",
      scheduled_date: "2026-11-09", start_time: "12:45", end_time: "14:45", location_details: "قاعة A-201",
      agenda_titles: ["اعتماد خطة AI للعام"], recipient_name_ar: "د. خليل",
    }, "data:image/jpeg;base64,", null);
    for (const text of ["اجتماع Playwright الشامل", "مجلس كلية IT", "قاعة A-201", "اعتماد خطة AI للعام", "المرجع: MTG-2026-000033"]) {
      expect(svg).toContain(`${RLE}${text}${PDF}`);
    }
  });
  it("still escapes markup inside the embedded text", () => {
    const svg = renderMeetingInvitationSvg({ title_ar: "اجتماع <script> & أخرى", scheduled_date: "2026-11-09" }, "data:image/jpeg;base64,", null);
    expect(svg).toContain(`${RLE}اجتماع &lt;script&gt; &amp; أخرى${PDF}`);
    expect(svg).not.toContain("<script>");
  });
});

describe("invitation layout with the wider university font", () => {
  it("wraps a long place onto two lines inside the dark box and keeps the closing sentence in reading order", () => {
    const svg = renderMeetingInvitationSvg({ title_ar: "اجتماع", scheduled_date: "2026-10-30", location_details: "قاعة الاجتماعات الكبرى، مبنى الإدارة", agenda_titles: [] }, "data:,", null);
    const placeLines = [...svg.matchAll(/<text x="496" y="(\d+)"[^>]*font-weight="700"[^>]*>([^<]+)<\/text>/g)].map((match) => match[2]);
    expect(placeLines).toHaveLength(2);
    expect(placeLines.map((line) => line.replace(/[\u202B\u202C]/g, "")).join(" ")).toBe("قاعة الاجتماعات الكبرى، مبنى الإدارة");
    expect(svg).toContain("‫يرجى الاطلاع على التفاصيل وتأكيد الحضور عبر نظام قرار.‬");
  });
});

it("marks a shortened agenda title instead of dropping its end silently", () => {
  const svg = renderMeetingInvitationSvg({ title_ar: "اجتماع", scheduled_date: "2026-10-30", agenda_titles: ["مناقشة واعتماد الميزانية السنوية الجديدة 2026/2027 وإقرار الخطة التشغيلية للعام القادم"] }, "data:,", null);
  expect(svg).toMatch(/…\u202C<\/text><\/g>/);
});
