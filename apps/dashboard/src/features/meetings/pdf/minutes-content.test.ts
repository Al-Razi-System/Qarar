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
