import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";
import type { MeetingAssignment, MeetingAssignments } from "../../model/live-meeting";
import { ItemAssignments, NEW_ASSIGNMENT_KEY, type AssignmentActivity } from "./item-assignments";

const options: MeetingAssignments["options"] = {
  users: [{ id: "u3", name_ar: "د. خالد" }, { id: "u2", name_ar: "د. هدى" }],
  units: [{ id: "g1", name_ar: "عمادة القبول" }],
  unit_types: [{ id: "ut1", name_ar: "الكليات" }],
};
const idle: AssignmentActivity = { key: null, errorKey: null, error: null };
const row = (patch: Partial<MeetingAssignment> = {}): MeetingAssignment => ({
  id: "s1", agenda_item_id: "a1", decision_id: "d1", title_ar: "تحديث الخطة الدراسية", description: null,
  assigned_user_id: "u3", assigned_user_name_ar: "د. خالد", assigned_unit_id: null, assigned_unit_name_ar: null,
  follow_up_user_id: "u2", follow_up_user_name_ar: "د. هدى", requires_evidence: true, due_date: "2026-11-15", status: "active", revision: 1, proposed_by_me: false, action_no: "TSK-2026-000007", action_status: "new", ...patch,
});

function setup(viewer: MeetingAssignments["viewer"], assignments: MeetingAssignment[] = [], extra: Partial<Parameters<typeof ItemAssignments>[0]> = {}) {
  const handlers = { onCreate: vi.fn(async () => true), onConfirm: vi.fn(), onWithdraw: vi.fn(), onSearchUsers: vi.fn(async (query: string) => query === "منى" ? [{ id: "outside", name_ar: "منى عبدالله", email: "mona@uni.test", job_title: "مديرة التخطيط" }] : []) };
  const props = { decisionId: "d1", assignments, viewer, options: viewer.can_issue || viewer.can_propose ? options : null, activity: idle, ...handlers, ...extra };
  const view = render(<ItemAssignments {...props} />);
  const add = screen.queryByRole("button", { name: "إضافة تكليف" }) ?? screen.queryByRole("button", { name: "اقتراح تكليف" });
  if (add) fireEvent.click(add);
  return { handlers, props, view };
}

describe("ItemAssignments", () => {
  it("offers a clear entry and opens the form in a dialog instead of burying it", () => {
    render(<ItemAssignments decisionId="d1" assignments={[]} viewer={{ can_issue: true, can_propose: false }} options={options} activity={idle} onCreate={vi.fn()} onConfirm={vi.fn()} onWithdraw={vi.fn()} />);
    expect(screen.queryByRole("form")).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "إضافة تكليف" }));
    expect(screen.getByRole("dialog", { name: "إضافة تكليف" })).toBeInTheDocument();
  });
  it("lets the chair issue an assignment, explaining what is missing first", async () => {
    const { handlers } = setup({ can_issue: true, can_propose: false });
    const issue = screen.getByRole("button", { name: "إصدار التكليف" });
    expect(issue).toBeDisabled();
    expect(screen.getByText("اكتب عنوان التكليف بخمسة أحرف على الأقل.")).toBeInTheDocument();
    await userEvent.type(screen.getByLabelText("عنوان التكليف"), "تحديث الخطة الدراسية");
    expect(screen.getByText("اختر مكلَّفاً واحداً على الأقل.")).toBeInTheDocument();
    await userEvent.type(screen.getByLabelText("البحث عن إضافة شخص أو جهة"), "عمادة");
    await userEvent.click(within(screen.getByRole("listbox")).getByRole("option", { name: "عمادة القبول" }));
    expect(issue).toBeEnabled();
    await userEvent.type(screen.getByLabelText("البحث عن المتابع (اختياري)"), "هدى");
    await userEvent.click(screen.getByRole("option", { name: "د. هدى" }));
    await userEvent.click(screen.getByLabelText("يتطلب أدلة إنجاز"));
    expect(screen.getByText("يُعتمد التكليف فور إصداره، ويُرسل إلى المكلَّف حين يرسل رئيس المجلس التكاليف بعد اعتماد المحضر.")).toBeInTheDocument();
    await userEvent.click(issue);
    expect(handlers.onCreate).toHaveBeenCalledWith(expect.objectContaining({ title: "تحديث الخطة الدراسية", targets: [{ kind: "unit", id: "g1", label: "عمادة القبول" }], dueDate: null, followUpId: "u2", requiresEvidence: true, clientRequestId: expect.any(String) }), "d1");
    expect(screen.getByLabelText("يتطلب أدلة إنجاز")).not.toBeChecked();
    expect(screen.getByLabelText("عنوان التكليف")).toHaveValue("");
  });

  it("shows a confirmed assignment that is not sent yet as waiting for the approved minutes, and lets the chair withdraw it", async () => {
    const { handlers } = setup({ can_issue: true, can_propose: false }, [row({ action_no: null, action_status: null })]);
    expect(screen.getByText("معتمد · يُرسل بعد اعتماد المحضر")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "سحب التكليف" }));
    expect(screen.getByText("يُلغى التكليف قبل إرساله.")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "تأكيد السحب" }));
    expect(handlers.onWithdraw).toHaveBeenCalled();
  });

  it("searches the whole university while typing and selects a non-member", async () => {
    const { handlers } = setup({ can_issue: true, can_propose: false });
    await userEvent.type(screen.getByLabelText("البحث عن إضافة شخص أو جهة"), "منى");
    await waitFor(() => expect(handlers.onSearchUsers).toHaveBeenCalledWith("منى"));
    await userEvent.click(await screen.findByRole("option", { name: /منى عبدالله.*مديرة التخطيط/ }));
    await userEvent.type(screen.getByLabelText("البحث عن المتابع (اختياري)"), "منى");
    await waitFor(() => expect(handlers.onSearchUsers).toHaveBeenCalledTimes(2));
    await userEvent.click((await screen.findAllByRole("option", { name: /منى عبدالله/ }))[0]);
    await userEvent.type(screen.getByLabelText("عنوان التكليف"), "إعداد التقرير التنفيذي");
    await userEvent.click(screen.getByRole("button", { name: "إصدار التكليف" }));
    expect(handlers.onCreate).toHaveBeenCalledWith(expect.objectContaining({ targets: [expect.objectContaining({ kind: "user", id: "outside" })], followUpId: "outside" }), "d1");
  });

  it("keeps the form on failure and shows why, and shows pending while saving", async () => {
    const onCreate = vi.fn(async () => false);
    const { props, view } = setup({ can_issue: false, can_propose: true }, [], { onCreate });
    await userEvent.type(screen.getByLabelText("عنوان التكليف"), "إبلاغ الأقسام");
    await userEvent.type(screen.getByLabelText("البحث عن إضافة شخص أو جهة"), "خالد");
    await userEvent.click(screen.getByRole("option", { name: "د. خالد" }));
    await userEvent.type(screen.getByLabelText("البحث عن المتابع (اختياري)"), "هدى");
    await userEvent.click(screen.getByRole("option", { name: "د. هدى" }));
    await userEvent.click(screen.getByRole("button", { name: "اقتراح التكليف" }));
    view.rerender(<ItemAssignments {...props} onCreate={onCreate} activity={{ key: null, errorKey: NEW_ASSIGNMENT_KEY, error: "صغ قرار البند أولاً، ثم أضف تكليفاته." }} />);
    expect(screen.getByRole("alert")).toHaveTextContent("صغ قرار البند أولاً");
    expect(screen.getByLabelText("عنوان التكليف")).toHaveValue("إبلاغ الأقسام");
    view.rerender(<ItemAssignments {...props} onCreate={onCreate} activity={{ key: NEW_ASSIGNMENT_KEY, errorKey: null, error: null }} />);
    expect(screen.getByRole("button", { name: "جارٍ الحفظ…" })).toBeDisabled();
    expect(screen.getByLabelText("عنوان التكليف")).toBeDisabled();
  });

  it("lets the chair confirm a proposal and asks once more before withdrawing an issued one", async () => {
    const proposal = row({ id: "s2", status: "proposed", action_no: null, action_status: null, revision: 0 });
    const { handlers } = setup({ can_issue: true, can_propose: false }, [row(), proposal]);
    const items = screen.getAllByRole("listitem");
    expect(within(items[0]).getByText("نافذ")).toBeInTheDocument();
    expect(within(items[0]).getByText("TSK-2026-000007")).toBeInTheDocument();
    expect(items[0]).toHaveTextContent("المتابع: د. هدى");
    expect(items[0]).toHaveTextContent("يتطلب أدلة إنجاز");
    expect(within(items[1]).getByText("مقترح بانتظار اعتماد الرئيس أو المقرر")).toBeInTheDocument();
    await userEvent.click(within(items[1]).getByRole("button", { name: "اعتماد التكليف" }));
    expect(handlers.onConfirm).toHaveBeenCalledWith(proposal);
    await userEvent.click(within(items[0]).getByRole("button", { name: "سحب التكليف" }));
    expect(handlers.onWithdraw).not.toHaveBeenCalled();
    expect(within(items[0]).getByText("تُلغى مهمة التنفيذ.")).toBeInTheDocument();
    await userEvent.click(within(items[0]).getByRole("button", { name: "تأكيد السحب" }));
    expect(handlers.onWithdraw).toHaveBeenCalledWith(row());
  });

  it("lets the rapporteur withdraw only their own proposal, and nobody withdraw a task already under way", () => {
    setup({ can_issue: false, can_propose: true }, [
      row({ id: "mine", status: "proposed", proposed_by_me: true, action_no: null, action_status: null }),
      row({ id: "other", status: "proposed", proposed_by_me: false, action_no: null, action_status: null }),
      row({ id: "issued" }),
    ]);
    const items = screen.getAllByRole("listitem");
    expect(within(items[0]).getByRole("button", { name: "سحب التكليف" })).toBeInTheDocument();
    expect(within(items[1]).queryByRole("button")).not.toBeInTheDocument();
    expect(within(items[2]).queryByRole("button")).not.toBeInTheDocument();
  });

  it("does not let the chair withdraw a task whose work has started", () => {
    setup({ can_issue: true, can_propose: false }, [row({ action_status: "in_progress" })]);
    expect(within(screen.getByRole("listitem")).queryByRole("button")).not.toBeInTheDocument();
  });

  it("shows a member the assignments without any form or action", () => {
    setup({ can_issue: false, can_propose: false }, [row({ action_status: "cancelled" })]);
    expect(screen.getByText("أُلغيت مهمته")).toBeInTheDocument();
    expect(screen.queryByRole("form")).not.toBeInTheDocument();
    expect(screen.queryByRole("button")).not.toBeInTheDocument();
  });

  it("shows nothing to a member when the decision has no assignment", () => {
    const { view } = setup({ can_issue: false, can_propose: false });
    expect(view.container).toBeEmptyDOMElement();
  });

  it("issues without a follow-up, leaving the chair to follow by default", async () => {
    const { handlers } = setup({ can_issue: true, can_propose: false });
    await userEvent.type(screen.getByLabelText("عنوان التكليف"), "إبلاغ عمادة القبول");
    await userEvent.type(screen.getByLabelText("البحث عن إضافة شخص أو جهة"), "عمادة");
    await userEvent.click(within(screen.getByRole("listbox")).getByRole("option", { name: "عمادة القبول" }));
    await userEvent.click(screen.getByRole("button", { name: "إصدار التكليف" }));
    expect(handlers.onCreate).toHaveBeenCalledWith(expect.objectContaining({ followUpId: null }), "d1");
  });

  it("closes an open people list when the user presses anywhere else", async () => {
    setup({ can_issue: true, can_propose: false });
    await userEvent.click(screen.getByLabelText("البحث عن إضافة شخص أو جهة"));
    expect(screen.getByRole("listbox")).toBeInTheDocument();
    await userEvent.click(screen.getByLabelText("عنوان التكليف"));
    expect(screen.queryByRole("listbox")).not.toBeInTheDocument();
  });

  it("shows who a unit type resolves to and sends only the people kept", async () => {
    const onPreview = vi.fn(async () => ({ count: 2, blockers: [], targets: [
      { target_kind: "unit" as const, target_unit_id: "d1", resolved_user_id: "p1", resolved_user_name_ar: "د. أحمد", resolved_unit_name_ar: "قسم الحاسوب" },
      { target_kind: "unit" as const, target_unit_id: "d2", resolved_user_id: "p2", resolved_user_name_ar: "د. منى", resolved_unit_name_ar: "قسم الشبكات" },
    ] }));
    const { handlers } = setup({ can_issue: true, can_propose: false }, [], { onPreview });
    await userEvent.type(screen.getByLabelText("عنوان التكليف"), "تحديث الخطط الدراسية");
    await userEvent.selectOptions(screen.getByLabelText("أو استهدف نوع جهة بالكامل"), "ut1");
    await userEvent.click(screen.getByRole("button", { name: "إضافة النوع" }));
    expect(await screen.findByText("د. أحمد")).toBeInTheDocument();
    expect(screen.getByText("د. منى")).toBeInTheDocument();
    expect(screen.getByText(/سيُكلَّف 2 أشخاص/)).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "إزالة د. منى" }));
    expect(screen.getByText(/سيُكلَّف 1 شخص/)).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "إصدار التكليف" }));
    expect(handlers.onCreate).toHaveBeenCalledWith(expect.objectContaining({ targets: [{ kind: "unit", id: "d1", label: "قسم الحاسوب" }] }), "d1");
  });

  it("will not issue while a unit without a responsible is still listed", async () => {
    const onPreview = vi.fn(async () => ({ count: 0, targets: [{ target_kind: "unit" as const, target_unit_id: "d3", resolved_user_id: null, resolved_user_name_ar: null, resolved_unit_name_ar: "قسم المكتبات" }], blockers: [{ target_unit_id: "d3", unit_name_ar: "قسم المكتبات", reason: "لا يوجد مسؤول محدد لهذه الوحدة." }] }));
    setup({ can_issue: true, can_propose: false }, [], { onPreview });
    await userEvent.type(screen.getByLabelText("عنوان التكليف"), "تحديث الخطط الدراسية");
    await userEvent.type(screen.getByLabelText("البحث عن إضافة شخص أو جهة"), "عمادة");
    await userEvent.click(within(screen.getByRole("listbox")).getByRole("option", { name: "عمادة القبول" }));
    expect(await screen.findByText("لا يوجد مسؤول محدد لهذه الوحدة.")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "إصدار التكليف" })).toBeDisabled();
    await userEvent.click(screen.getByRole("button", { name: "إزالة قسم المكتبات" }));
    expect(screen.getByText("أُزيل كل المكلَّفين؛ اختر مكلَّفاً واحداً على الأقل.")).toBeInTheDocument();
  });

  it("keeps the resolved people and the ready button when the room refreshes around the open form", async () => {
    const answer = { count: 1, blockers: [], targets: [{ target_kind: "unit" as const, target_unit_id: "g1", resolved_user_id: "p1", resolved_user_name_ar: "د. أحمد", resolved_unit_name_ar: "عمادة القبول" }] };
    const onPreview = vi.fn(async () => answer);
    const { props, view } = setup({ can_issue: true, can_propose: false }, [], { onPreview });
    await userEvent.type(screen.getByLabelText("عنوان التكليف"), "تحديث الخطط الدراسية");
    await userEvent.type(screen.getByLabelText("البحث عن إضافة شخص أو جهة"), "عمادة");
    await userEvent.click(within(screen.getByRole("listbox")).getByRole("option", { name: "عمادة القبول" }));
    expect(await screen.findByText("د. أحمد")).toBeInTheDocument();
    const before = onPreview.mock.calls.length;
    // Every room signal re-renders the parent, which passes a new function for the same question.
    const later = vi.fn(async () => answer);
    view.rerender(<ItemAssignments {...props} onPreview={later} />);
    await new Promise((resolve) => setTimeout(resolve, 400));
    expect(onPreview.mock.calls.length + later.mock.calls.length).toBe(before);
    expect(screen.getByRole("button", { name: "إصدار التكليف" })).toBeEnabled();
  });
});
