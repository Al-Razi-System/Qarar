import { describe, expect, it } from "vitest";
import { parseMinutesContent } from "./minutes-content";

const content = `qarar:markdown:v1
# محضر الاجتماع السادس

تنبيه: انعقد الاجتماع بنصاب غير مكتمل.

-   **رقم الاجتماع:** MTG-2026-000001

-   **الزمان:** 2026-12-08 من الساعة 10:00:00 إلى 11:00:00

<table style="min-width: 75px;"><colgroup><col></colgroup><tbody><tr><th><p>م</p></th><th><p>الاسم</p></th></tr><tr><td><p>1</p></td><td><p>تركي القباني</p></td></tr></tbody></table>

## النتائج والقرارات

**الموضوع الرابع:** متابعة سير الاختبارات.

**القرار (4):** اعتماد ما ورد.

_رقم القرار في النظام: DEC-2026-000001_

-   تكليف: خطة الامتحانات. المكلَّف: أحمد. المدة: 2 يوماً (TSK-2026-000001، TSK-2026-000002).
`;

describe("parseMinutesContent", () => {
  const blocks = parseMinutesContent(content);
  const text = JSON.stringify(blocks);

  it("keeps every part of the draft: title, notice, list, table, headings, labelled paragraphs", () => {
    expect(blocks.map((b) => b.type)).toEqual(["title", "list", "table", "heading", "labelled", "labelled", "list", "notice"]);
  });
  it("drops system identifiers wherever they appear", () => {
    expect(text).not.toMatch(/MTG-|DEC-|TSK-|رقم القرار في النظام|رقم الاجتماع/);
  });
  it("writes ISO dates in Arabic and trims seconds from times", () => {
    expect(text).toContain("8 ديسمبر 2026م");
    expect(text).toContain("10:00 إلى 11:00");
    expect(text).not.toContain("2026-12-08");
  });
  it("reads the table cells without markup", () => {
    const table = blocks.find((b) => b.type === "table");
    expect(table).toMatchObject({ header: ["م", "الاسم"], rows: [["1", "تركي القباني"]] });
  });
  it("starts the results on a new page", () => {
    expect(blocks.find((b) => b.type === "heading")).toMatchObject({ level: 2, text: "النتائج والقرارات", pageBreak: true });
  });
  it("splits the label of a labelled paragraph from its text", () => {
    expect(blocks.filter((b) => b.type === "labelled")[0]).toMatchObject({ label: "الموضوع الرابع", text: "متابعة سير الاختبارات." });
  });

  it("moves notices to the end, in their order, below the rest of the text", () => {
    const moved = parseMinutesContent("# عنوان\n\nتنبيه: أول\n\nنص عادي\n\nتنبيه: ثان\n\nهذا وقد أنهى المجلس اجتماعه.");
    expect(moved.map((b) => b.type)).toEqual(["title", "paragraph", "paragraph", "notice", "notice"]);
    expect(moved.at(-1)).toMatchObject({ text: "تنبيه: ثان" });
  });
});

describe("formatting written in the editor reaches the PDF", () => {
  const formatted = parseMinutesContent(`qarar:markdown:v1
<h1 style="text-align: center">محضر الاجتماع</h1>

<p style="text-align: center">عُقد <strong>الاجتماع</strong> في <span style="color: #b91c1c; font-size: 20px">القاعة</span></p>

فقرة فيها **عريض** و<u>مسطر</u> و~~مشطوب~~ و<span style="background-color: #fef08a">مظلل</span> و[رابط](https://example.com).

فقرة عادية بلا تنسيق.

1.  البند الأول
2.  البند **الثاني**

> اقتباس من اللائحة

---

<h2 style="text-align: left">عنوان</h2>
`);
  it("keeps alignment of paragraphs and headings, and reads an aligned main heading as the title", () => {
    expect(formatted[0]).toEqual({ type: "title", text: "محضر الاجتماع" });
    expect(formatted[1]).toMatchObject({ type: "paragraph", align: "center", text: "عُقد الاجتماع في القاعة" });
    expect(formatted.at(-1)).toMatchObject({ type: "heading", level: 2, align: "left", text: "عنوان" });
  });
  it("carries bold, underline, strike, colour, size and highlight as runs, and a link as its words", () => {
    expect(formatted[1]).toMatchObject({ runs: [{ text: "عُقد " }, { text: "الاجتماع", bold: true }, { text: " في " }, { text: "القاعة", color: "#b91c1c", size: 20 }] });
    const runs = (formatted[2] as { runs: { text: string }[] }).runs;
    expect(runs).toEqual([{ text: "فقرة فيها " }, { text: "عريض", bold: true }, { text: " و" }, { text: "مسطر", underline: true }, { text: " و" }, { text: "مشطوب", strike: true }, { text: " و" }, { text: "مظلل", background: "#fef08a" }, { text: " ورابط." }]);
  });
  it("leaves plain text without runs, numbers an ordered list, and reads quotes and rules", () => {
    expect(formatted[3]).toEqual({ type: "paragraph", text: "فقرة عادية بلا تنسيق." });
    expect(formatted[4]).toMatchObject({ type: "list", ordered: true, items: ["البند الأول", "البند الثاني"] });
    expect(formatted[5]).toMatchObject({ type: "quote", text: "اقتباس من اللائحة" });
    expect(formatted[6]).toEqual({ type: "rule" });
  });
});

it("keeps the place of each decision of one topic in its label", () => {
  const several = parseMinutesContent("qarar:markdown:v1\n**القرار (4-1):** اعتماد ما ورد.\n\n- تكليف: إبلاغ الكليات. المكلَّف: أحمد.\n\n**القرار (4-2):** تشكيل لجنة.");
  expect(several.map((block) => block.type)).toEqual(["labelled", "list", "labelled"]);
  expect(several.filter((block) => block.type === "labelled")).toMatchObject([{ label: "القرار (4-1)" }, { label: "القرار (4-2)", text: "تشكيل لجنة." }]);
});
