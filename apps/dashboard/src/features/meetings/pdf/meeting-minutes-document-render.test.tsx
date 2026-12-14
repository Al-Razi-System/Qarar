// @vitest-environment node
import { readFileSync, writeFileSync } from "node:fs";
import { renderToBuffer } from "@react-pdf/renderer";
import { expect, it } from "vitest";
import type { MeetingDetail, MeetingMinutes } from "../model/meeting";
import { MeetingMinutesDocument } from "./meeting-minutes-document";

const meeting = { id: "m", meeting_no: "MTG-2026-000001", title_ar: "الاجتماع السادس لمجلس الجامعة للعام 2026م" } as unknown as MeetingDetail;
const table = (rows: string[][]) => `<table><tbody>${rows.map((row, i) => `<tr>${row.map((cell) => `<${i ? "td" : "th"}><p>${cell}</p></${i ? "td" : "th"}>`).join("")}</tr>`).join("")}</tbody></table>`;
const minutes = {
  status: "approved", approved_at: "2026-12-02T06:00:00Z", final_content_hash: "abc123", decisions: [],
  content_final: `qarar:markdown:v1
# محضر الاجتماع السادس لمجلس الجامعة للعام 2026م

تنبيه: انعقد الاجتماع واتُخذت قراراته بنصاب غير مكتمل. السبب: اجتماع مهم

-   **الزمان:** 2026-12-08 من الساعة 10:00:00 إلى 11:00:00

-   **المكان:** استديو الجامعة

عقد مجلس الجامعة جلسته بحضور الأعضاء التالية أسماؤهم:

${table([["م", "الاسم", "الصفة"], ["1", "تركي القباني", "عضو المجلس"], ["2", "عمار الذيباني", "مقرر المجلس"]])}

وقد استهل رئيس المجلس الاجتماع بسم الله الرحمن الرحيم، ثم استعرض جدول الأعمال كما يلي:

${table([["المحور", "الرقم", "الموضوع"], ["أولاً: الافتتاح", "1", "قراءة وإقرار جدول الأعمال."], ["", "2", "متابعة سير اختبارات نهاية الفصل الدراسي الأول 1448 هـ الموافق 2026/2027م."]])}

## النتائج والقرارات

وقد ناقش المجلس المواضيع المدرجة في جدول أعماله واتخذ إزاءها القرارات اللازمة كما يلي:

### أولاً: الافتتاح

**الموضوع الأول:** مناقشة وإقرار جدول الأعمال.

**الحيثيات:** اطلع المجلس على جدول الأعمال المقترح.

**القرار (1):** الموافقة على جدول الأعمال.

_رقم القرار في النظام: DEC-2026-000001_

-   تكليف: خطة الامتحانات. المكلَّف: أحمد جمال الدين. المتابع: خليل الوجيه (TSK-2026-000001).

**جهة التنفيذ:** أحمد جمال الدين

هذا وقد أنهى المجلس اجتماعه عند الساعة 11:00 من اليوم ذاته.

تنبيه: انعقد الاجتماع بنصاب غير مكتمل. السبب: اجتماع مهم`,
  approvals: [{ id: "a1", name_ar: "عمار الذيباني", approval_status: "approved", signed_at: "2026-12-02T06:00:00Z", signature_strokes: [[[0, 0], [10, 10], [20, 4]]] }, { id: "a2", name_ar: "خليل الوجيه", approval_status: "approved", signed_at: "2026-12-02T06:00:00Z", signature_strokes: [[[0, 0], [10, 10], [20, 4]]] }],
} as unknown as MeetingMinutes;

it("renders the minutes on the university letterhead", async () => {
  const letterhead = `data:image/png;base64,${readFileSync("public/brand/razi-letterhead.png").toString("base64")}`;
  const buffer = await renderToBuffer(MeetingMinutesDocument({ meeting, minutes, letterhead }) as Parameters<typeof renderToBuffer>[0]);
  expect(buffer.subarray(0, 4).toString()).toBe("%PDF");
  if (process.env.QARAR_PDF_SAMPLE) writeFileSync(process.env.QARAR_PDF_SAMPLE, buffer);
}, 60_000);

it("renders minutes the chair approved before all signatures: who has not signed and who signed afterwards", async () => {
  const letterhead = `data:image/png;base64,${readFileSync("public/brand/razi-letterhead.png").toString("base64")}`;
  const early = { ...minutes, approval_basis: "chair_before_all_signatures", chair_approved_by_name_ar: "أ.د. خليل الوجيه", chair_approval_reason: "سفر بعض الأعضاء",
    chair_approval_signed_count: 2, chair_approval_total_count: 4,
    approvals: [...(minutes.approvals ?? []),
      { id: "a8", name_ar: "تركي القباني", approval_status: "pending", updated_at: "x", signed_at: null, signature_strokes: null },
      { id: "a9", name_ar: "أحمد جمال الدين", approval_status: "approved", updated_at: "x", signed_at: "2026-12-05T06:00:00Z", signature_strokes: [[[0, 0], [10, 10], [20, 4]]] }] } as unknown as MeetingMinutes;
  const buffer = await renderToBuffer(MeetingMinutesDocument({ meeting, minutes: early, letterhead }) as Parameters<typeof renderToBuffer>[0]);
  expect(buffer.subarray(0, 4).toString()).toBe("%PDF");
  if (process.env.QARAR_PDF_SAMPLE_EARLY) writeFileSync(process.env.QARAR_PDF_SAMPLE_EARLY, buffer);
}, 60_000);

it("renders a formatted draft preview: alignment, colours, highlight, numbered list, quote and rule", async () => {
  const draft = { ...minutes, status: "draft", approvals: [], approved_at: null, final_content_hash: null,
    content_final: `qarar:markdown:v1
<h1 style="text-align: center">محضر الاجتماع</h1>

<p style="text-align: justify">فقرة <strong>عريضة</strong> و<span style="color: #b91c1c; font-size: 20px">ملونة</span> و<span style="background-color: #fef08a">مظللة</span> و<u>مسطرة</u> و~~مشطوبة~~.</p>

1.  البند الأول
2.  البند الثاني

> اقتباس

---` } as unknown as MeetingMinutes;
  const pdf = await renderToBuffer(MeetingMinutesDocument({ meeting, minutes: draft, letterhead: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==", draft: true }) as Parameters<typeof renderToBuffer>[0]);
  expect(pdf.subarray(0, 4).toString()).toBe("%PDF");
});

/** Every string a document element would print, with its style. */
function printed(node: unknown, style: unknown[] = [], found: { text: string; style: unknown[] }[] = []) {
  if (typeof node === "string") found.push({ text: node, style });
  else if (Array.isArray(node)) node.forEach((child) => printed(child, style, found));
  else if (node && typeof node === "object" && "props" in node) {
    const element = node as unknown as { props: { children?: unknown; style?: unknown }; type: unknown };
    if (typeof element.type === "function") printed((element.type as (p: unknown) => unknown)(element.props), style, found);
    else printed(element.props.children, [...style, element.props.style], found);
  }
  return found;
}

it("opens every line with a right-to-left mark, so a line that starts with a number keeps it at the start", () => {
  const draft = { ...minutes, approvals: [], content_final: "qarar:markdown:v1\nبحضور كل من:\n\n1- م. أسامه المعاينه - مدير إدارة تقنية المعلومات\n\n2- م. عمر أبو سند" } as unknown as MeetingMinutes;
  const texts = printed(MeetingMinutesDocument({ meeting, minutes: draft, letterhead: "x", draft: true })).map((entry) => entry.text);
  expect(texts).toContain("‏1- م. أسامه المعاينه - مدير إدارة تقنية المعلومات‏");
  expect(texts).toContain("‏2- م. عمر أبو سند‏");
});

it("leaves a blank line above every topic", () => {
  const draft = { ...minutes, approvals: [], content_final: "qarar:markdown:v1\n**الموضوع الأول:** مناقشة جدول الأعمال." } as unknown as MeetingMinutes;
  const topic = printed(MeetingMinutesDocument({ meeting, minutes: draft, letterhead: "x" })).find((entry) => entry.text.includes("الموضوع الأول"));
  const marginTop = (topic?.style.flat().find((style) => style && typeof style === "object" && "marginTop" in style) as { marginTop: number }).marginTop;
  expect(marginTop).toBeGreaterThanOrEqual(24);
});

it("sets right to left on every piece of printed text, so a wrapped line ending in a Latin word keeps its period at the end", () => {
  const draft = { ...minutes, approvals: [], content_final: "qarar:markdown:v1\n**الحيثيات:** تم استعراض المحضر السابق للاجتماع كملف pdf.\n\nفقرة فيها **عريض** وعادي" } as unknown as MeetingMinutes;
  const pieces = printed(MeetingMinutesDocument({ meeting, minutes: draft, letterhead: "x", draft: true }))
    .filter((entry) => /الحيثيات|كملف pdf|عريض|فقرة فيها/.test(entry.text));
  expect(pieces.length).toBeGreaterThanOrEqual(3);
  // The piece's own style, not a parent's: react-pdf does not pass direction down to nested text.
  for (const piece of pieces) expect([piece.style.at(-1)].flat().some((style) => (style as { direction?: string } | undefined)?.direction === "rtl")).toBe(true);
});
