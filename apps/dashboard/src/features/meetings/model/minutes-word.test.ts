import { describe, expect, it } from "vitest";
import { INSTRUCTION_MARKDOWN_PREFIX } from "@/shared/content/instruction-markdown";
import { minutesWordDocument } from "./minutes-word";

describe("minutesWordDocument", () => {
  it("keeps the minutes' formatting in a right-to-left document Word opens", () => {
    const html = minutesWordDocument({ title: "محضر الاجتماع السادس", council: "مجلس الدراسات العليا", meetingNo: "MTG-2026-000005", date: "2026-12-22",
      content: `${INSTRUCTION_MARKDOWN_PREFIX}## القرارات\n\n**أولاً:** الموافقة\n\n| البند | القرار |\n| --- | --- |\n| 1 | موافقة |`, draft: false });
    expect(html).toContain('xmlns:w="urn:schemas-microsoft-com:office:word"');
    expect(html).toContain('dir="rtl"');
    expect(html).toContain("<h2>القرارات</h2>");
    expect(html).toContain("<strong>أولاً:</strong>");
    expect(html).toContain("<table>");
    expect(html).toContain("MTG-2026-000005");
    expect(html).not.toContain("مسودة غير معتمدة");
  });
  it("marks a draft, escapes the heading and drops anything unsafe in the text", () => {
    const html = minutesWordDocument({ title: "محضر <b>", content: `${INSTRUCTION_MARKDOWN_PREFIX}نص <script>alert(1)</script>`, draft: true });
    expect(html).toContain("مسودة غير معتمدة");
    expect(html).toContain("محضر &lt;b&gt;");
    expect(html).not.toContain("<script>");
  });
});
