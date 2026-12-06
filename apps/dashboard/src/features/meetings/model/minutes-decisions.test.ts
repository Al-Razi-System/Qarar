import { describe, expect, it } from "vitest";
import { decisionsMissingFromMinutes, plainMinutesText, type MinutesDecision } from "./minutes-decisions";

const decisions: MinutesDecision[] = [
  { id: "d1", decision_no: "DEC-1", decision_text: "اعتماد الخطة بعد تعديل الميزانية." },
  { id: "d2", decision_no: "DEC-2", decision_text: "تشكيل لجنة المراجعة." },
];

describe("decisionsMissingFromMinutes", () => {
  it("returns nothing when the minutes carry every current decision text", () => {
    expect(decisionsMissingFromMinutes("  محضر\nالقرار: اعتماد الخطة بعد تعديل الميزانية.\nالقرار: تشكيل لجنة المراجعة.  ", decisions)).toEqual([]);
  });

  it("returns the decisions whose text changed after the draft", () => {
    expect(decisionsMissingFromMinutes("القرار: اعتماد الخطة كما وردت.\nالقرار: تشكيل لجنة المراجعة.", decisions).map((d) => d.decision_no)).toEqual(["DEC-1"]);
  });

  it("treats a missing decision list as nothing to check", () => {
    expect(decisionsMissingFromMinutes("أي نص", undefined)).toEqual([]);
  });

  it("ignores markdown formatting when looking for a decision", () => {
    const text = "qarar:markdown:v1\n**القرار (1):** اعتماد الخطة بعد تعديل الميزانية\\.\n\n**القرار (2):** تشكيل  لجنة\nالمراجعة.";
    expect(decisionsMissingFromMinutes(text, decisions)).toEqual([]);
  });

  it("reduces a text to its plain words", () => {
    expect(plainMinutesText("qarar:markdown:v1\n**عنوان** و\\* نجمة\n\nسطر")).toBe("عنوان و* نجمة سطر");
  });
});
