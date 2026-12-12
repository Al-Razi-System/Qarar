import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";
import type { MeetingDetail, MeetingMinutes } from "../model/meeting";
import { MeetingMinutesWorkspace } from "./meeting-minutes-workspace";

const meeting: MeetingDetail = { id: "m1", title_ar: "اجتماع المجلس", status: "waiting_for_minutes" };
const minutes: MeetingMinutes = {
  id: "min1", status: "generated", updated_at: "2026-10-10T10:00:00Z", viewer_can_edit: true, approvals: [],
  decisions: [{ id: "d1", decision_no: "DEC-2026-000014", decision_text: "اعتماد الخطة بعد تعديل الميزانية." }],
};

function setup(text: string, overrides: Partial<MeetingMinutes> = {}, onAdoptDecisionWording?: (...args: unknown[]) => Promise<void>) {
  const onSubmit = vi.fn();
  const props = { meeting, minutes: { ...minutes, ...overrides }, onAdoptDecisionWording, loading: false, onTextChange: vi.fn(), onGenerate: vi.fn(), onSave: vi.fn(), onSubmit, onSign: vi.fn(async () => undefined), onReturn: vi.fn(async () => undefined), onDecideReturn: vi.fn(async () => undefined), onWithdraw: vi.fn(async () => undefined), onApproveEarly: vi.fn(async () => undefined), onCancelReturn: vi.fn(async () => undefined) };
  return { onSubmit, view: render(<MeetingMinutesWorkspace {...props} text={text} />), props };
}

describe("MeetingMinutesWorkspace and the current decision text", () => {
  it("blocks submission with the reason beside it while a decision text is out of date", () => {
    setup("محضر اجتماع المجلس\nالقرار: اعتماد الخطة كما وردت في الموضوع.");
    expect(screen.getByRole("button", { name: "تثبيت النسخة وإرسالها لجميع الحاضرين" })).toBeDisabled();
    expect(screen.getByRole("heading", { name: "قرار تختلف صياغته في المحضر عن نصه المسجّل" })).toBeInTheDocument();
    expect(screen.getByText("DEC-2026-000014")).toBeInTheDocument();
    expect(screen.getByText(/من اختصاص رئيس المجلس أو مقرره/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "اعتماد صياغة المحضر نصاً للقرار" })).not.toBeInTheDocument();
  });

  it("lets the rapporteur adopt the wording the minutes give the decision, without regenerating the draft", async () => {
    const adopt = vi.fn(async () => undefined);
    setup("qarar:markdown:v1\n**القرار (1):** اعتماد الخطة بعد تعديل الميزانية ومراجعة الجدول الزمني\\.\n\n**جهة التنفيذ:** الإدارة المالية",
      { viewer_can_edit_decisions: true }, adopt);
    expect(screen.getByLabelText("صياغته في المحضر، وهي التي ستُعتمد")).toHaveValue("اعتماد الخطة بعد تعديل الميزانية ومراجعة الجدول الزمني.");
    await userEvent.click(screen.getByRole("button", { name: "اعتماد صياغة المحضر نصاً للقرار" }));
    expect(adopt).toHaveBeenCalledWith(expect.objectContaining({ id: "d1" }), "اعتماد الخطة بعد تعديل الميزانية ومراجعة الجدول الزمني.");
  });

  it("refuses a wording the minutes do not contain, with the reason beside it", async () => {
    setup("محضر اجتماع المجلس\nالقرار: اعتماد الخطة كما وردت في الموضوع.", { viewer_can_edit_decisions: true }, vi.fn(async () => undefined));
    await userEvent.type(screen.getByLabelText("صياغته في المحضر، وهي التي ستُعتمد"), "صياغة لا وجود لها في المحضر");
    expect(screen.getByText(/هذه الصياغة ليست في نص المحضر كما هو/)).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "اعتماد صياغة المحضر نصاً للقرار" })).toBeDisabled();
  });

  it("shows the server refusal beside the decision", async () => {
    setup("qarar:markdown:v1\n**القرار (1):** اعتماد الخطة بعد تعديل الميزانية ومراجعة الجدول الزمني.",
      { viewer_can_edit_decisions: true }, vi.fn(async () => { throw new Error("عُدِّل القرار من مستخدم آخر؛ أعد التحميل ثم أعد المحاولة."); }));
    await userEvent.click(screen.getByRole("button", { name: "اعتماد صياغة المحضر نصاً للقرار" }));
    expect(await screen.findByText("عُدِّل القرار من مستخدم آخر؛ أعد التحميل ثم أعد المحاولة.")).toBeInTheDocument();
  });

  it("asks before a regenerated draft replaces the edited text", async () => {
    const { props } = setup("محضر اجتماع المجلس\nالقرار: اعتماد الخطة بعد تعديل الميزانية.");
    await userEvent.click(screen.getByRole("button", { name: /تجهيز مسودة من بيانات الجلسة/ }));
    expect(props.onGenerate).not.toHaveBeenCalled();
    await userEvent.click(screen.getByRole("button", { name: "استبدال النص الحالي" }));
    expect(props.onGenerate).toHaveBeenCalledTimes(1);
  });

  it("allows submission once the minutes carry the current text", async () => {
    const { onSubmit } = setup("محضر اجتماع المجلس\nالقرار: اعتماد الخطة بعد تعديل الميزانية.");
    expect(screen.queryByText(/لا يُرسل المحضر للمصادقة/)).not.toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "تثبيت النسخة وإرسالها لجميع الحاضرين" }));
    expect(onSubmit).toHaveBeenCalledTimes(1);
  });

  it("opens the rich editor with the table and heading tools for the rapporteur", async () => {
    setup("qarar:markdown:v1\n## النتائج\n\n**القرار (1):** اعتماد الخطة بعد تعديل الميزانية\\.");
    expect(await screen.findByRole("toolbar", { name: /تنسيق نص المحضر/ })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "إدراج جدول" })).toBeInTheDocument();
    expect(screen.getByRole("tab", { name: /محرر/ })).toBeInTheDocument();
    expect(screen.queryByText("اختياري")).not.toBeInTheDocument();
    // The decision is carried although the formatting escapes and bolds its words.
    expect(screen.queryByText(/لا يُرسل المحضر للمصادقة/)).not.toBeInTheDocument();
  });
});

describe("MeetingMinutesWorkspace return requests (owner decision 8 December 2026)", () => {
  const out: MeetingDetail = { id: "m1", title_ar: "اجتماع المجلس", status: "waiting_for_approval" };
  const base: MeetingMinutes = {
    id: "min1", status: "ready_for_approval", updated_at: "2026-12-08T09:00:00Z", content_final: "نص المحضر النهائي للمصادقة",
    approvals: [{ id: "a1", name_ar: "العضو أ", approval_status: "approved", updated_at: "2026-12-08T09:05:00Z", is_mine: true, can_request_return: true }],
  };
  function render2(minutes: MeetingMinutes, overrides: Partial<Pick<Parameters<typeof MeetingMinutesWorkspace>[0], "onReturn" | "onDecideReturn" | "onWithdraw" | "onApproveEarly" | "onCancelReturn">> = {}) {
    const props = { meeting: out, minutes, text: "", loading: false, onTextChange: vi.fn(), onGenerate: vi.fn(), onSave: vi.fn(), onSubmit: vi.fn(),
      onSign: vi.fn(async () => undefined), onReturn: vi.fn(async () => undefined), onDecideReturn: vi.fn(async () => undefined), onWithdraw: vi.fn(async () => undefined), onApproveEarly: vi.fn(async () => undefined), onCancelReturn: vi.fn(async () => undefined), ...overrides };
    render(<MeetingMinutesWorkspace {...props} />);
    return props;
  }

  it("lets a signer, even one who signed, send a reasoned request to the chair without changing the minutes", async () => {
    const props = render2(base);
    await userEvent.click(screen.getByRole("button", { name: "طلب إعادة" }));
    expect(screen.getByText(/لا يتغير المحضر ولا التوقيعات حتى يوافق/)).toBeInTheDocument();
    const send = screen.getByRole("button", { name: "إرسال الطلب لرئيس المجلس" });
    expect(send).toBeDisabled();
    await userEvent.type(screen.getByLabelText("سبب الإعادة"), "بند التعيينات ناقص");
    await userEvent.click(send);
    expect(props.onReturn).toHaveBeenCalledWith(expect.objectContaining({ id: "a1" }), "بند التعيينات ناقص");
  });

  it("keeps a refused request's error inside its dialog", async () => {
    render2(base, { onReturn: vi.fn(async () => { throw new Error("لديك طلب إعادة قيد نظر رئيس المجلس."); }) });
    await userEvent.click(screen.getByRole("button", { name: "طلب إعادة" }));
    await userEvent.type(screen.getByLabelText("سبب الإعادة"), "بند التعيينات ناقص");
    await userEvent.click(screen.getByRole("button", { name: "إرسال الطلب لرئيس المجلس" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("لديك طلب إعادة قيد نظر رئيس المجلس.");
    expect(screen.getByRole("dialog")).toBeInTheDocument();
  });

  it("tells every signer that a return is under the chair's review", () => {
    render2({ ...base, pending_return_requests: 1 });
    expect(screen.getByText(/يوجد طلب إعادة للمحضر قيد نظر رئيس المجلس/)).toBeInTheDocument();
  });

  it("lets the chair reject a request only with a reason, or accept it", async () => {
    const request = { id: "r1", requested_by_user_id: "u2", requested_by_name_ar: "العضو ب", reason: "بند التعيينات ناقص", status: "pending" as const,
      created_at: "2026-12-08T09:10:00Z", updated_at: "2026-12-08T09:10:00Z", can_decide: true };
    const props = render2({ ...base, viewer_can_decide_returns: true, pending_return_requests: 1, return_requests: [request] });
    await userEvent.click(screen.getByRole("button", { name: "رفض" }));
    const reject = screen.getByRole("button", { name: "رفض الطلب" });
    expect(reject).toBeDisabled();
    await userEvent.type(screen.getByLabelText("سبب الرفض"), "البند مذكور في الملحق");
    await userEvent.click(reject);
    expect(props.onDecideReturn).toHaveBeenCalledWith(request, "reject", "البند مذكور في الملحق");
    await userEvent.click(screen.getByRole("button", { name: "قبول وإعادة المحضر" }));
    expect(screen.getByText(/تُحفظ التوقيعات الحالية مع هذه النسخة/)).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "قبول وإعادة المحضر للتعديل" }));
    expect(props.onDecideReturn).toHaveBeenLastCalledWith(request, "accept", "");
  });

  it("offers the chair or rapporteur to withdraw the minutes for editing with a reason", async () => {
    const props = render2({ ...base, viewer_can_withdraw: true });
    await userEvent.click(screen.getByRole("button", { name: "سحب المحضر للتعديل" }));
    await userEvent.type(screen.getByLabelText("سبب السحب"), "استكمال بند التعيينات");
    await userEvent.click(screen.getAllByRole("button", { name: "سحب المحضر للتعديل" }).at(-1)!);
    expect(props.onWithdraw).toHaveBeenCalledWith("استكمال بند التعيينات");
  });

  it("does not offer a member the withdrawal or the decision", () => {
    render2(base);
    expect(screen.queryByRole("button", { name: "سحب المحضر للتعديل" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "رفض" })).not.toBeInTheDocument();
  });

  it("lets the requester cancel their own pending request after confirming", async () => {
    const props = render2({ ...base, pending_return_requests: 1, return_requests: [{ id: "r1", requested_by_user_id: "u1", reason: "بند ناقص في المحضر", status: "pending", created_at: "2026-12-09T09:00:00Z", updated_at: "2026-12-09T09:00:00Z", is_mine: true, can_cancel: true }] });
    await userEvent.click(screen.getByRole("button", { name: "سحب طلبي" }));
    expect(props.onCancelReturn).not.toHaveBeenCalled();
    expect(screen.getByText(/يبقى المحضر والتوقيعات كما هي/)).toBeInTheDocument();
    await userEvent.click(screen.getAllByRole("button", { name: "سحب طلبي" }).at(-1)!);
    expect(props.onCancelReturn).toHaveBeenCalledWith(expect.objectContaining({ id: "r1" }));
  });

  it("names a cancelled request in Arabic and offers no action on it", () => {
    render2({ ...base, return_requests: [{ id: "r1", requested_by_user_id: "u1", reason: "بند ناقص في المحضر", status: "cancelled", created_at: "2026-12-09T09:00:00Z", updated_at: "2026-12-09T09:10:00Z", is_mine: true }] });
    expect(screen.getByText("سحبه مقدّمه")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "سحب طلبي" })).not.toBeInTheDocument();
  });
});

describe("MeetingMinutesWorkspace chair approval before all signatures (owner decision 9 December 2026)", () => {
  const out: MeetingDetail = { id: "m1", title_ar: "اجتماع المجلس", status: "waiting_for_approval" };
  const early = { is_chair: true, can_approve: true, total: 13, signed: 7, needed: 7, viewer_signed: true, rapporteur_signed: true, leaders_pending: 0, pending_returns: 0 };
  const waiting: MeetingMinutes = {
    id: "min1", status: "ready_for_approval", updated_at: "2026-12-09T09:00:00Z", content_final: "نص المحضر النهائي للمصادقة", early_approval: early,
    approvals: [{ id: "a1", name_ar: "الرئيس", approval_status: "approved", updated_at: "2026-12-09T09:05:00Z", is_mine: true }, { id: "a2", name_ar: "العضو ب", approval_status: "pending", updated_at: "2026-12-09T09:00:00Z" }],
  };
  function show(meeting: MeetingDetail, minutes: MeetingMinutes, onApproveEarly = vi.fn(async () => undefined)) {
    render(<MeetingMinutesWorkspace meeting={meeting} minutes={minutes} text="" loading={false} onTextChange={vi.fn()} onGenerate={vi.fn()} onSave={vi.fn()} onSubmit={vi.fn()}
      onSign={vi.fn(async () => undefined)} onReturn={vi.fn(async () => undefined)} onDecideReturn={vi.fn(async () => undefined)} onWithdraw={vi.fn(async () => undefined)} onApproveEarly={onApproveEarly} onCancelReturn={vi.fn(async () => undefined)} />);
    return onApproveEarly;
  }

  it("approves only after a written reason, saying what the approval does", async () => {
    const onApproveEarly = show(out, waiting);
    await userEvent.click(screen.getByRole("button", { name: "اعتماد المحضر الآن" }));
    expect(screen.getByText(/وقّع 7 من 13 حاضراً. باعتمادك يُقفل المحضر ويُغلق الاجتماع/)).toBeInTheDocument();
    const confirm = screen.getByRole("button", { name: "اعتماد المحضر وإغلاق الاجتماع" });
    expect(confirm).toBeDisabled();
    await userEvent.type(screen.getByLabelText("سبب الاعتماد قبل اكتمال التوقيعات"), "سفر بعض الأعضاء والقرارات عاجلة");
    await userEvent.click(confirm);
    expect(onApproveEarly).toHaveBeenCalledWith("سفر بعض الأعضاء والقرارات عاجلة");
  });

  it("disables the approval and names each unmet condition beside it", () => {
    show(out, { ...waiting, early_approval: { ...early, can_approve: false, signed: 5, rapporteur_signed: false, pending_returns: 1 } });
    expect(screen.getByRole("button", { name: "اعتماد المحضر الآن" })).toBeDisabled();
    expect(screen.getByText(/لم يتحقق: لم يوقّع مقرر المجلس بعد/)).toBeInTheDocument();
    expect(screen.getByText(/لم يتحقق: وقّع 5 من 13 حاضراً، واللازم 7 على الأقل/)).toBeInTheDocument();
    expect(screen.getByText(/لم يتحقق: ابتّ في طلب الإعادة المعلّق أولاً/)).toBeInTheDocument();
    expect(screen.getByText(/تحقق: وقّعتَ المحضر/)).toBeInTheDocument();
  });

  it("keeps a refused approval inside its dialog with what was typed", async () => {
    show(out, waiting, vi.fn(async () => { throw new Error("يوجد طلب إعادة قيد النظر؛ ابتّ فيه قبل اعتماد المحضر."); }));
    await userEvent.click(screen.getByRole("button", { name: "اعتماد المحضر الآن" }));
    await userEvent.type(screen.getByLabelText("سبب الاعتماد قبل اكتمال التوقيعات"), "سفر بعض الأعضاء");
    await userEvent.click(screen.getByRole("button", { name: "اعتماد المحضر وإغلاق الاجتماع" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("يوجد طلب إعادة قيد النظر");
    expect(screen.getByLabelText("سبب الاعتماد قبل اكتمال التوقيعات")).toHaveValue("سفر بعض الأعضاء");
  });

  it("does not offer the approval to a rapporteur or member", () => {
    show(out, { ...waiting, early_approval: { ...early, is_chair: false, can_approve: false } });
    expect(screen.queryByRole("button", { name: "اعتماد المحضر الآن" })).not.toBeInTheDocument();
  });

  it("after the approval, says who approved and why, marks who has not signed, and lets them sign", () => {
    show({ ...out, status: "closed" }, { ...waiting, status: "approved", early_approval: null, approval_basis: "chair_before_all_signatures", chair_approved_by_name_ar: "أ.د. الرئيس",
      chair_approval_reason: "سفر بعض الأعضاء", chair_approval_signed_count: 7, chair_approval_total_count: 13,
      approvals: [waiting.approvals![0], { ...waiting.approvals![1], is_mine: true, can_respond: true }] });
    expect(screen.getByText(/اعتمده رئيس المجلس أ.د. الرئيس قبل اكتمال التوقيعات، وقد وقّع عند الاعتماد 7 من 13 حاضراً/)).toBeInTheDocument();
    expect(screen.getByText("سفر بعض الأعضاء")).toBeInTheDocument();
    expect(screen.getByText("لم يوقّع حتى تاريخ الاعتماد")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "توقيع المحضر المعتمد" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "اعتماد المحضر الآن" })).not.toBeInTheDocument();
  });
});
