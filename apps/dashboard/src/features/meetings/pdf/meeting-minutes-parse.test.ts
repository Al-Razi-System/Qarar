import { describe, expect, it } from "vitest";
import { parseMinuteItems } from "./meeting-minutes-document";

const items = [
  { id: "a", agenda_order: 1, topic: { title_ar: "اعتماد الخطة" } },
  { id: "b", agenda_order: 2, topic: { title_ar: "تشكيل اللجنة" } },
] as unknown as Parameters<typeof parseMinuteItems>[1];

describe("parseMinuteItems", () => {
  it("reads the summary and assignments out of the Al-Razi markdown layout", () => {
    const text = [
      "qarar:markdown:v1", "### أولاً: الشؤون الأكاديمية", "",
      "**الموضوع الأول:** اعتماد الخطة", "", "**الحيثيات:** ناقش المجلس الخطة\\.", "", "**القرار (1):** اعتماد الخطة\\.", "", "*رقم القرار في النظام: DEC-1*", "",
      "- تكليف: تحديث الخطة\\. المكلَّف: عضو\\.", "", "**جهة التنفيذ:** عضو", "",
      "**الموضوع الثاني:** تشكيل اللجنة", "", "**الحيثيات:** لا ملاحظات", "",
    ].join("\n");
    const parsed = parseMinuteItems(text, items);
    expect(parsed.get("a")).toEqual({ notes: "ناقش المجلس الخطة.", assignments: ["تحديث الخطة. المكلَّف: عضو."] });
    expect(parsed.get("b")?.notes).toBe("لا ملاحظات");
  });

  it("still reads the numbered plain layout of older minutes", () => {
    const text = "1. اعتماد الخطة\nتم النقاش\nالقرار: اعتماد\n2. تشكيل اللجنة\nملخص آخر";
    const parsed = parseMinuteItems(text, items);
    expect(parsed.get("a")?.notes).toBe("تم النقاش");
    expect(parsed.get("b")?.notes).toBe("ملخص آخر");
  });
});
