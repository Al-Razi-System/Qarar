import { describe, expect, it } from "vitest";
import { decisionsMissingFromMinutes, minutesWordingFor, plainMinutesText, type MinutesDecision } from "./minutes-decisions";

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

describe("minutesWordingFor", () => {
  const minutes = [
    "qarar:markdown:v1",
    "**الموضوع الرابع:** التقرير الشهري",
    "",
    "**القرار (4):** اعتماد ما ورد في موضوع: التقرير الشهري.  ",
    "قرر المجلس عقد جلسة مع نائب رئيس الجامعة وعمداء الكليات\\.",
    "",
    "-   كلية طب الأسنان: إنشاء وحدة البحوث.",
    "    ",
    "-   تكليف: معالجة الملاحظات. المكلَّف: تركي. المتابع: خليل. بلا موعد إنجاز محدد.",
    "    ",
    "",
    "**جهة التنفيذ:** تركي",
    "",
    "### ثالثاً: الشؤون الأكاديمية",
    "",
    "**القرار (5):** اعتماد ما ورد في موضوع: سير الدراسة.",
    "",
    "-   التعميم على الكليات بالإلتزام بالتقويم الجامعي.",
    "",
    "هذا وقد أنهى المجلس اجتماعه.",
  ].join("\n");
  const fourth: MinutesDecision = { id: "d4", decision_no: "DEC-4", decision_text: "اعتماد ما ورد في موضوع: التقرير الشهري.\nقرر المجلس عقد جلسة مع عمداء الكليات.\n- كلية طب الأسنان: إنشاء وحدة البحوث." };
  const fifth: MinutesDecision = { id: "d5", decision_no: "DEC-5", decision_text: "اعتماد ما ورد في موضوع: سير الدراسة.\n- تكليف الكليات بالإلتزام بالتقويم الجامعي" };

  it("reads the decision as the minutes word it, without the assignments that follow", () => {
    expect(minutesWordingFor(minutes, fourth)).toBe("اعتماد ما ورد في موضوع: التقرير الشهري.\nقرر المجلس عقد جلسة مع نائب رئيس الجامعة وعمداء الكليات.\n- كلية طب الأسنان: إنشاء وحدة البحوث.");
  });

  it("picks the block that matches the decision, not the first one", () => {
    expect(minutesWordingFor(minutes, fifth)).toBe("اعتماد ما ورد في موضوع: سير الدراسة.\n- التعميم على الكليات بالإلتزام بالتقويم الجامعي.");
  });

  it("returns wording that clears the check once adopted", () => {
    const adopted = { ...fourth, decision_text: minutesWordingFor(minutes, fourth) ?? "" };
    expect(decisionsMissingFromMinutes(minutes, [adopted])).toEqual([]);
  });

  it("returns nothing when no block in the minutes resembles the decision", () => {
    expect(minutesWordingFor(minutes, { id: "x", decision_no: "DEC-9", decision_text: "قرار لا علاقة له بالمحضر إطلاقاً." })).toBeNull();
  });
});

describe("a topic with several decisions", () => {
  const text = "qarar:markdown:v1\n**القرار (4-1):** اعتماد خطة البرنامج للعام القادم.\n\n- تكليف: إبلاغ الكليات. المكلَّف: أحمد. المتابع: هدى.\n\n**جهة التنفيذ:** أحمد\n\n**القرار (4-2):** اعتماد خطة البرنامج البديلة بعد المراجعة.\n\n**الموضوع الخامس:** آخر";
  const main: MinutesDecision = { id: "a", decision_no: "DEC-1", decision_text: "اعتماد خطة البرنامج للعام القادم." };
  const alternative: MinutesDecision = { id: "b", decision_no: "DEC-2", decision_text: "اعتماد خطة البرنامج البديلة." };

  it("reads each numbered block on its own", () => {
    expect(minutesWordingFor(text, alternative, [main, alternative])).toBe("اعتماد خطة البرنامج البديلة بعد المراجعة.");
  });

  it("never offers wording that is already the other decision's text", () => {
    const onlyFirst = text.slice(0, text.indexOf("**القرار (4-2)"));
    expect(minutesWordingFor(onlyFirst, alternative, [main, alternative])).toBeNull();
  });
});
