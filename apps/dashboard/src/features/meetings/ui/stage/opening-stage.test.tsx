import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { OpeningStage } from "./opening-stage";
import type { OpeningItem, OpeningItemView } from "../../model/agenda-structure";

const liveMeetingRpc = vi.hoisted(() => vi.fn());
vi.mock("../../api/live-meeting-client", () => ({ liveMeetingRpc }));

const base: OpeningItem[] = [
  { key: "agenda_approval", order: 1, status: "pending", title_ar: "قراءة وإقرار جدول الأعمال" },
  { key: "previous_minutes_approval", order: 2, status: "pending", title_ar: "قراءة وإقرار محضر الاجتماع السابق" },
  { key: "previous_decisions_follow_up", order: 3, status: "pending", title_ar: "متابعة تنفيذ القرارات السابقة" },
];
const idle = { pendingKey: null, error: null };
const agendaView: OpeningItemView = {
  item: { key: "agenda_approval", order: 1, status: "in_discussion" }, default_resolution_text: "أقرّ المجلس جدول أعمال الاجتماع.", can_run: true,
  agenda: [{ agenda_item_id: "a", agenda_order: 1, title_ar: "موضوع أول", topic_no: "T-1", domain_id: "d", domain_name_ar: "الشؤون الأكاديمية" }],
};

beforeEach(() => liveMeetingRpc.mockReset());

describe("OpeningStage", () => {
  it("offers «فتح مناقشة البند» to the chair and shows nothing of the item until it is opened", async () => {
    const onOpen = vi.fn();
    render(<OpeningStage meetingId="m" items={base} canRun activity={idle} onOpen={onOpen} onConfirm={vi.fn()} />);
    expect(liveMeetingRpc).not.toHaveBeenCalled();
    await userEvent.setup().click(screen.getByRole("button", { name: "فتح مناقشة جدول الأعمال" }));
    expect(onOpen).toHaveBeenCalledWith("agenda_approval");
  });
  it("shows a member the open button disabled, with the reason beside it", () => {
    render(<OpeningStage meetingId="m" items={base} canRun={false} activity={idle} onOpen={vi.fn()} onConfirm={vi.fn()} />);
    const button = screen.getByRole("button", { name: "فتح مناقشة جدول الأعمال" }) as HTMLButtonElement;
    expect(button.disabled).toBe(true);
    expect(button.getAttribute("aria-describedby")).toBeTruthy();
    expect(screen.getByText(/ينتظر رئيس المجلس/)).toBeTruthy();
  });
  it("shows a member the confirm button disabled while the item is under discussion", async () => {
    liveMeetingRpc.mockResolvedValue(agendaView);
    const items = base.map((i, n) => (n === 0 ? { ...i, status: "in_discussion" as const } : i));
    render(<OpeningStage meetingId="m" items={items} canRun={false} activity={idle} onOpen={vi.fn()} onConfirm={vi.fn()} />);
    const button = await screen.findByRole("button", { name: "إقرار جدول الأعمال" }) as HTMLButtonElement;
    expect(button.disabled).toBe(true);
    expect(screen.getByText(/يُقرّ البند رئيس المجلس/)).toBeTruthy();
  });
  it("lets the chair add a topic before the agenda is approved, and gives a member no such button", async () => {
    liveMeetingRpc.mockResolvedValue(agendaView);
    const onAddTopic = vi.fn();
    const items = base.map((i, n) => (n === 0 ? { ...i, status: "in_discussion" as const } : i));
    const { unmount } = render(<OpeningStage meetingId="m" items={items} canRun activity={idle} onOpen={vi.fn()} onConfirm={vi.fn()} onAddTopic={onAddTopic} />);
    await userEvent.setup().click(await screen.findByRole("button", { name: "إضافة موضوع قبل الإقرار" }));
    expect(onAddTopic).toHaveBeenCalledTimes(1);
    unmount();
    render(<OpeningStage meetingId="m" items={items} canRun={false} activity={idle} onOpen={vi.fn()} onConfirm={vi.fn()} onAddTopic={onAddTopic} />);
    await screen.findByRole("button", { name: "إقرار جدول الأعمال" });
    expect(screen.queryByRole("button", { name: "إضافة موضوع قبل الإقرار" })).toBeNull();
  });
  it("shows the agenda and confirms the default wording as it is", async () => {
    liveMeetingRpc.mockResolvedValue(agendaView);
    const onConfirm = vi.fn();
    const items = base.map((i, n) => (n === 0 ? { ...i, status: "in_discussion" as const } : i));
    render(<OpeningStage meetingId="m" items={items} canRun activity={idle} onOpen={vi.fn()} onConfirm={onConfirm} />);
    expect(await screen.findByText("موضوع أول")).toBeTruthy();
    expect(screen.getByText("الشؤون الأكاديمية")).toBeTruthy();
    await userEvent.setup().click(screen.getByRole("button", { name: "إقرار جدول الأعمال" }));
    expect(onConfirm).toHaveBeenCalledWith("agenda_approval", "أقرّ المجلس جدول أعمال الاجتماع.");
  });
  it("lets the chair edit the wording before confirming and blocks an empty one", async () => {
    liveMeetingRpc.mockResolvedValue(agendaView);
    const onConfirm = vi.fn();
    const user = userEvent.setup();
    const items = base.map((i, n) => (n === 0 ? { ...i, status: "in_discussion" as const } : i));
    render(<OpeningStage meetingId="m" items={items} canRun activity={idle} onOpen={vi.fn()} onConfirm={onConfirm} />);
    await screen.findByText("موضوع أول");
    await user.click(screen.getByRole("button", { name: "تعديل الصيغة" }));
    const field = screen.getByLabelText("نص الإقرار");
    await user.clear(field);
    expect((screen.getByRole("button", { name: "إقرار جدول الأعمال" }) as HTMLButtonElement).disabled).toBe(true);
    await user.type(field, "أقرّ المجلس الجدول بعد تعديل");
    await user.click(screen.getByRole("button", { name: "إقرار جدول الأعمال" }));
    expect(onConfirm).toHaveBeenCalledWith("agenda_approval", "أقرّ المجلس الجدول بعد تعديل");
  });
  it("shows a load failure in place and retries", async () => {
    liveMeetingRpc.mockRejectedValueOnce(new Error("تعذر تحميل المحتوى")).mockResolvedValueOnce(agendaView);
    const items = base.map((i, n) => (n === 0 ? { ...i, status: "in_discussion" as const } : i));
    render(<OpeningStage meetingId="m" items={items} canRun activity={idle} onOpen={vi.fn()} onConfirm={vi.fn()} />);
    expect((await screen.findByRole("alert")).textContent).toContain("تعذر تحميل المحتوى");
    await userEvent.setup().click(screen.getByRole("button", { name: "إعادة المحاولة" }));
    await waitFor(() => expect(screen.getByText("موضوع أول")).toBeTruthy());
  });
  it("shows tasks with their execution level for the follow-up item", async () => {
    liveMeetingRpc.mockResolvedValue({
      item: { key: "previous_decisions_follow_up", order: 3, status: "in_discussion" }, default_resolution_text: "اطّلع المجلس على المتابعة.", can_run: true,
      summary: { total: 1, completed: 0, overdue: 1, not_started: 0, average_progress: 40 },
      decisions: [{ decision_id: "d", decision_no: "D-1", decision_text: "اعتماد الخطة", agenda_title_ar: null, tasks: [{ id: "t", action_no: "A-1", title_ar: "إعداد الخطة", status: "in_progress", progress_percent: 40, due_date: "2026-11-01", overdue: true, assignee_ar: "د. أحمد" }] }],
    });
    const items = base.map((i, n) => (n === 2 ? { ...i, status: "in_discussion" as const } : i));
    render(<OpeningStage meetingId="m" items={items} canRun activity={idle} onOpen={vi.fn()} onConfirm={vi.fn()} />);
    expect(await screen.findByText("إعداد الخطة")).toBeTruthy();
    expect(screen.getByText("قيد التنفيذ")).toBeTruthy();
    expect(screen.getByText("تجاوزت موعدها")).toBeTruthy();
    expect(screen.getByRole("progressbar").getAttribute("aria-valuenow")).toBe("40");
  });
});
