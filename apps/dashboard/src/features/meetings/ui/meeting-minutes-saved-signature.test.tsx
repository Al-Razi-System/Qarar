import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, describe, expect, it, vi } from "vitest";
import type { MeetingDetail, MeetingMinutes } from "../model/meeting";

const { read, write } = vi.hoisted(() => ({ read: vi.fn(), write: vi.fn() }));
vi.mock("@/shared/lib/saved-signature", () => ({ readSavedSignature: read, writeSavedSignature: write }));
// jsdom has no canvas geometry; the pad is replaced by a button that draws one fixed signature.
vi.mock("@/shared/ui/signature-pad", async (original) => ({
  ...(await original<typeof import("@/shared/ui/signature-pad")>()),
  SignaturePad: ({ value, onChange }: { value: unknown[]; onChange: (v: unknown) => void }) => <div><output aria-label="محتوى المربع">{JSON.stringify(value)}</output><button type="button" onClick={() => onChange(DRAWN)}>ارسم بيدك</button></div>,
}));
import { MeetingMinutesWorkspace } from "./meeting-minutes-workspace";

const DRAWN = [[[0.2, 0.2], [0.4, 0.4]]];
const SAVED = [[[0.1, 0.1], [0.9, 0.9]]];
const meeting: MeetingDetail = { id: "m1", title_ar: "اجتماع المجلس", status: "waiting_for_approval" };
const minutes: MeetingMinutes = {
  id: "min1", status: "ready_for_approval", updated_at: "2026-12-09T09:00:00Z", content_final: "نص المحضر النهائي",
  approvals: [{ id: "a1", name_ar: "العضو أ", approval_status: "pending", updated_at: "2026-12-09T09:05:00Z", is_mine: true, can_respond: true }],
};
function setup(onSign = vi.fn(async () => undefined)) {
  render(<MeetingMinutesWorkspace meeting={meeting} minutes={minutes} text="" loading={false} onTextChange={vi.fn()} onGenerate={vi.fn()} onSave={vi.fn()} onSubmit={vi.fn()}
    onSign={onSign} onReturn={vi.fn(async () => undefined)} onDecideReturn={vi.fn(async () => undefined)} onWithdraw={vi.fn(async () => undefined)} onApproveEarly={vi.fn(async () => undefined)} onCancelReturn={vi.fn(async () => undefined)} />);
  return onSign;
}
const open = () => userEvent.click(screen.getByRole("button", { name: "فتح مربع توقيعي" }));
beforeEach(() => { read.mockReset(); write.mockReset(); });

describe("saved signature in the minutes signing box (owner decision 9 December 2026)", () => {
  it("never fills the box by itself; the button places the saved signature and signing stays a separate act", async () => {
    read.mockResolvedValue({ revision: 3, has_signature: true, strokes: SAVED });
    const onSign = setup(); await open();
    const use = await screen.findByRole("button", { name: "استخدام توقيعي المحفوظ" });
    expect(screen.getByLabelText("محتوى المربع")).toHaveTextContent("[]");
    expect(screen.getByRole("button", { name: "توقيع ومصادقة" })).toBeDisabled();
    await userEvent.click(use);
    expect(screen.getByLabelText("محتوى المربع")).toHaveTextContent(JSON.stringify(SAVED));
    expect(onSign).not.toHaveBeenCalled();
    await userEvent.click(screen.getByRole("button", { name: "توقيع ومصادقة" }));
    expect(onSign).toHaveBeenCalledWith(minutes.approvals![0], SAVED);
    expect(screen.queryByRole("button", { name: /حفظ هذا التوقيع|تحديث توقيعي المحفوظ/ })).not.toBeInTheDocument();
  });

  it("offers to keep a hand-drawn signature after it is accepted, and saves it on request", async () => {
    read.mockResolvedValue({ revision: 0, has_signature: false, strokes: null });
    write.mockResolvedValue({ revision: 1, has_signature: true });
    setup(); await open();
    await screen.findByRole("button", { name: "ارسم بيدك" });
    expect(screen.queryByRole("button", { name: "استخدام توقيعي المحفوظ" })).not.toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "ارسم بيدك" }));
    await userEvent.click(screen.getByRole("button", { name: "توقيع ومصادقة" }));
    expect(write).not.toHaveBeenCalled();
    await userEvent.click(await screen.findByRole("button", { name: "حفظ هذا التوقيع" }));
    expect(write).toHaveBeenCalledWith(DRAWN, 0);
    expect(await screen.findByText(/تم حفظ توقيعك/)).toBeInTheDocument();
  });

  it("offers to update the saved signature when the drawn one differs, and can be declined", async () => {
    read.mockResolvedValue({ revision: 3, has_signature: true, strokes: SAVED });
    setup(); await open();
    await screen.findByRole("button", { name: "استخدام توقيعي المحفوظ" });
    await userEvent.click(screen.getByRole("button", { name: "ارسم بيدك" }));
    await userEvent.click(screen.getByRole("button", { name: "توقيع ومصادقة" }));
    expect(await screen.findByRole("button", { name: "تحديث توقيعي المحفوظ" })).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "ليس الآن" }));
    expect(screen.queryByRole("button", { name: "تحديث توقيعي المحفوظ" })).not.toBeInTheDocument();
    expect(write).not.toHaveBeenCalled();
  });

  it("shows a failed save beside the offer and keeps it for another try", async () => {
    read.mockResolvedValue({ revision: 0, has_signature: false, strokes: null });
    write.mockRejectedValue(new Error("تغيّر توقيعك المحفوظ في صفحة أخرى؛ أعد تحميله قبل التعديل"));
    setup(); await open();
    await userEvent.click(await screen.findByRole("button", { name: "ارسم بيدك" }));
    await userEvent.click(screen.getByRole("button", { name: "توقيع ومصادقة" }));
    await userEvent.click(await screen.findByRole("button", { name: "حفظ هذا التوقيع" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("تغيّر توقيعك المحفوظ");
    expect(screen.getByRole("button", { name: "حفظ هذا التوقيع" })).toBeEnabled();
  });

  it("still signs by hand when the saved signature cannot be loaded, and offers nothing it cannot check", async () => {
    read.mockRejectedValue(new Error("down"));
    const onSign = setup(); await open();
    expect(await screen.findByText(/تعذر تحميل توقيعك المحفوظ/)).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "ارسم بيدك" }));
    await userEvent.click(screen.getByRole("button", { name: "توقيع ومصادقة" }));
    expect(onSign).toHaveBeenCalledWith(minutes.approvals![0], DRAWN);
    expect(screen.queryByRole("button", { name: "حفظ هذا التوقيع" })).not.toBeInTheDocument();
  });

  it("keeps a rejected signing inside the box and offers no saving", async () => {
    read.mockResolvedValue({ revision: 0, has_signature: false, strokes: null });
    setup(vi.fn(async () => { throw new Error("تغيّر المحضر؛ أعد تحميله."); })); await open();
    await userEvent.click(await screen.findByRole("button", { name: "ارسم بيدك" }));
    await userEvent.click(screen.getByRole("button", { name: "توقيع ومصادقة" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("تغيّر المحضر");
    expect(screen.getByRole("button", { name: "توقيع ومصادقة" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "حفظ هذا التوقيع" })).not.toBeInTheDocument();
  });
});
