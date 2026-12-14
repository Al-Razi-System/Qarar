import { act, cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { MinutesAmendmentsPanel } from "./minutes-amendments-panel";

const rpc = vi.hoisted(() => vi.fn());
vi.mock("../api/meetings-client", async (original) => ({ ...(await original<typeof import("../api/meetings-client")>()), meetingRpc: rpc }));
vi.mock("@/shared/lib/saved-signature", () => ({ readSavedSignature: vi.fn(async () => ({ revision: 1, has_signature: false, strokes: null })) }));
vi.mock("@/shared/ui/instruction-editor", () => ({
  InstructionEditor: ({ value, onChange }: { value: string; onChange: (v: string) => void }) => <textarea aria-label="نص المحضر المعدّل" value={value} onChange={(e) => onChange(e.target.value)} />,
}));
vi.mock("./minutes-pdf-preview", () => ({ MinutesPdfPreview: () => <p>معاينة</p> }));
vi.mock("@/shared/ui/signature-pad", () => ({ SignaturePad: ({ onChange }: { onChange: (v: number[][][]) => void }) => <button type="button" onClick={() => onChange([[[0, 0], [1, 1]]])}>ارسم</button> }));

const ORIGINAL = "نص المحضر المعتمد وفيه اسم الطالب أحمد محمد";
const applied = { id: "a0", amendment_no: 1, kind: "spelling", reason: "تصحيح اسم الطالب في البند الثاني", applied_at: "2026-12-14T10:00:00Z",
  chair_name_ar: "الرئيس", chair_signed_at: "2026-12-14T10:00:00Z", chair_signature_strokes: [], rapporteur_name_ar: "المقرر", rapporteur_signed_at: "2026-12-14T09:00:00Z", rapporteur_signature_strokes: [] };
const open = (extra: Record<string, unknown> = {}) => ({ id: "a1", amendment_no: 2, kind: "wording", reason: "تحسين صياغة الفقرة الأولى", status: "draft",
  content: ORIGINAL, content_before: ORIGINAL, updated_at: "v1", chair_name_ar: null, chair_signed_at: null, rapporteur_name_ar: null, rapporteur_signed_at: null,
  viewer_signed: false, viewer_slot_taken: false, ...extra });
const settle = (ms = 0) => act(async () => { await vi.advanceTimersByTimeAsync(ms); });

describe("MinutesAmendmentsPanel", () => {
  beforeEach(() => { vi.useFakeTimers(); rpc.mockReset(); });
  afterEach(() => { cleanup(); vi.useRealTimers(); });

  it("shows applied amendments to every reader, without offering to amend", async () => {
    rpc.mockResolvedValue({ viewer_role: null, viewer_can_amend: false, open: null, applied: [applied] });
    render(<MinutesAmendmentsPanel meetingId="m1" onApplied={vi.fn()} />); await settle();
    expect(screen.getByText(/وقّعه رئيس المجلس الرئيس ومقرره المقرر/)).toBeTruthy();
    expect(screen.queryByRole("button", { name: /تعديل المحضر المعتمد/ })).toBeNull();
  });

  it("lets the chair open an amendment with its kind and reason", async () => {
    rpc.mockImplementation(async (contract: string) => contract === "get_minutes_amendments_v2"
      ? { viewer_role: "chair", viewer_can_amend: true, open: rpc.mock.calls.some(([c]) => c === "start_minutes_amendment_v2") ? open() : null, applied: [] } : { amendment_id: "a1" });
    render(<MinutesAmendmentsPanel meetingId="m1" onApplied={vi.fn()} />); await settle();
    fireEvent.click(screen.getByRole("button", { name: /تعديل المحضر المعتمد/ }));
    const openButton = screen.getByRole("button", { name: "فتح التعديل" });
    expect(openButton).toHaveProperty("disabled", true);
    fireEvent.click(screen.getByRole("radio", { name: "لغوي" }));
    fireEvent.change(screen.getByLabelText("سبب التعديل"), { target: { value: "تحسين الصياغة اللغوية للفقرة" } });
    fireEvent.click(openButton); await settle();
    expect(rpc).toHaveBeenCalledWith("start_minutes_amendment_v2", expect.objectContaining({ p_meeting_id: "m1", p_kind: "language", p_reason: "تحسين الصياغة اللغوية للفقرة" }));
    expect(screen.getByLabelText("نص المحضر المعدّل")).toBeTruthy();
  });

  it("saves an edit by itself, then signs with the confirmation and reports the application", async () => {
    const onApplied = vi.fn();
    rpc.mockImplementation(async (contract: string) => {
      if (contract === "get_minutes_amendments_v2") return { viewer_role: "rapporteur", viewer_can_amend: true, open: open(), applied: [] };
      if (contract === "save_minutes_amendment_v2") return { updated_at: "v2" };
      if (contract === "sign_minutes_amendment_v2") return { applied: true };
      return null;
    });
    render(<MinutesAmendmentsPanel meetingId="m1" onApplied={onApplied} />); await settle();
    const sign = screen.getByRole("button", { name: /توقيع التعديل بصفتك مقرر المجلس/ });
    expect(sign).toHaveProperty("disabled", true);
    expect(screen.getByText("عدّل نص المحضر قبل التوقيع.")).toBeTruthy();
    fireEvent.change(screen.getByLabelText("نص المحضر المعدّل"), { target: { value: "نص المحضر المعتمد وفيه اسم الطالب أحمد محمود" } });
    await settle(2_100);
    expect(rpc).toHaveBeenCalledWith("save_minutes_amendment_v2", { p_amendment_id: "a1", p_content: "نص المحضر المعتمد وفيه اسم الطالب أحمد محمود", p_expected_updated_at: "v1" });
    expect(screen.getByText("حُفظ التعديل.")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: /توقيع التعديل بصفتك مقرر المجلس/ })); await settle();
    fireEvent.click(screen.getByRole("button", { name: "ارسم" }));
    const confirm = screen.getByRole("button", { name: "توقيع التعديل" });
    expect(confirm).toHaveProperty("disabled", true);
    fireEvent.click(screen.getByRole("checkbox"));
    fireEvent.click(confirm); await settle();
    expect(rpc).toHaveBeenCalledWith("sign_minutes_amendment_v2", expect.objectContaining({ p_amendment_id: "a1", p_confirm_no_substance: true, p_expected_updated_at: "v2" }));
    await settle();
    expect(onApplied).toHaveBeenCalled();
  });

  it("keeps a signed amendment locked until the editor chooses to drop the signature, and shows a save failure in place", async () => {
    rpc.mockImplementation(async (contract: string) => {
      if (contract === "get_minutes_amendments_v2") return { viewer_role: "chair", viewer_can_amend: true, applied: [],
        open: open({ status: "awaiting_signatures", content: "نص معدّل وقّعه المقرر قبل قليل في المحضر", rapporteur_name_ar: "المقرر", rapporteur_signed_at: "2026-12-14T09:00:00Z" }) };
      if (contract === "save_minutes_amendment_v2") throw new Error("تغيّر التعديل منذ فتحته؛ حدّث الصفحة ثم أعد المحاولة.");
      return null;
    });
    render(<MinutesAmendmentsPanel meetingId="m1" onApplied={vi.fn()} />); await settle();
    expect(screen.getByText(/وقّع \(المقرر\)/)).toBeTruthy();
    expect(screen.queryByLabelText("نص المحضر المعدّل")).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: /تعديل النص وإسقاط التوقيع/ }));
    fireEvent.change(screen.getByLabelText("نص المحضر المعدّل"), { target: { value: "نص معدّل آخر يكتبه الرئيس الآن في المحضر" } });
    await settle(2_100);
    expect(screen.getByRole("alert").textContent).toContain("تغيّر التعديل منذ فتحته");
  });
});
