import { describe, expect, it } from "vitest";
import { renderMeetingInvitationSvg } from "./meeting-invitation";

const RLE = "‫"; const PDF = "‬";
const plain = (svg: string) => svg.replace(/[\u202B\u202C]/g, "");
const height = (svg: string) => Number(svg.match(/<svg[^>]*height="(\d+)"/)![1]);
const yOf = (svg: string, marker: string) => Number(svg.match(new RegExp(`data-part="${marker}"[^>]*?transform="translate\\(0 (\\d+)\\)"`))![1]);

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

describe("formal letter", () => {
  it("addresses the named member and opens and closes like an official letter", () => {
    const svg = plain(renderMeetingInvitationSvg({ title_ar: "اجتماع المجلس", governance_unit_name_ar: "مجلس الدراسات العليا", scheduled_date: "2026-12-22", recipient_name_ar: "أ.م.د/ نجيب إسكندر" }, "data:,", null));
    expect(svg).toContain("سعادة/ أ.م.د/ نجيب إسكندر");
    expect(svg).toContain("تحية طيبة وبعد،");
    expect(svg).toContain("وتفضلوا بقبول خالص التحية والتقدير،");
    expect(svg).toContain("أمانة مجلس الدراسات العليا");
  });
  it("addresses the council's members when the invitation has no named recipient", () => {
    const svg = plain(renderMeetingInvitationSvg({ title_ar: "اجتماع", governance_unit_name_ar: "مجلس الجامعة", scheduled_date: "2026-12-22" }, "data:,", null));
    expect(svg).toContain("السادة أعضاء مجلس الجامعة المحترمون");
  });
  it("shows the day, the time and the place each in its own card, a long place on two lines", () => {
    const svg = plain(renderMeetingInvitationSvg({ title_ar: "اجتماع", scheduled_date: "2026-10-30", start_time: "10:00:00", end_time: "12:00:00", location_details: "قاعة الاجتماعات الكبرى، مبنى الإدارة الرئيسي" }, "data:,", null));
    for (const label of ["اليوم والتاريخ", "الوقت", "المكان"]) expect(svg).toContain(`>${label}<`);
    expect(svg).toMatch(/direction="ltr"[^>]*>10:00 – 12:00</);
    const place = [...svg.matchAll(/data-place-line="\d"[^>]*>([^<]+)</g)].map((match) => match[1]);
    expect(place.length).toBe(2);
    expect(place.join(" ")).toBe("قاعة الاجتماعات الكبرى، مبنى الإدارة الرئيسي");
  });
});

describe("agenda", () => {
  const many = Array.from({ length: 15 }, (_, index) => `البند ${index + 1}`);
  it("lists every item up to twelve and counts the rest instead of dropping them silently", () => {
    const svg = plain(renderMeetingInvitationSvg({ title_ar: "اجتماع", scheduled_date: "2026-10-30", agenda_titles: many }, "data:,", null));
    expect(svg).toContain(">البند 12<");
    expect(svg).not.toContain(">البند 13<");
    expect(svg).toContain("و3 بنود أخرى تُعرض كاملة في نظام قرار");
    expect(svg).toContain("جدول الأعمال (15 بنداً)");
  });
  it("wraps a long title onto a second line instead of cutting it", () => {
    const title = "تسجيل عناوين وخطط رسائل الماجستير لعشرين طالباً من طلبة برنامج مجموعة هائل سعيد أنعم – إدارة الأعمال";
    const svg = plain(renderMeetingInvitationSvg({ title_ar: "اجتماع", scheduled_date: "2026-10-30", agenda_titles: [title] }, "data:,", null));
    const rows = [...svg.matchAll(/data-agenda-line="\d"[^>]*>([^<]+)</g)].map((match) => match[1]);
    expect(rows.length).toBe(2);
    expect(rows.join(" ")).toBe(title);
  });
  it("grows the page with the agenda, so the footer never overlaps it", () => {
    const short = renderMeetingInvitationSvg({ title_ar: "اجتماع", scheduled_date: "2026-10-30", agenda_titles: ["بند"], meeting_url: "https://q/x" }, "data:,", undefined);
    const long = renderMeetingInvitationSvg({ title_ar: "اجتماع", scheduled_date: "2026-10-30", agenda_titles: many, meeting_url: "https://q/x" }, "data:,", undefined);
    expect(height(long)).toBeGreaterThan(height(short));
    expect(yOf(long, "footer")).toBeGreaterThan(yOf(long, "agenda-end"));
  });
});
