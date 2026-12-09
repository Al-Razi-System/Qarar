import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, expect, it, vi } from "vitest";

const { read, write } = vi.hoisted(() => ({ read: vi.fn(), write: vi.fn() }));
vi.mock("@/shared/lib/saved-signature", async (original) => ({ ...(await original<typeof import("@/shared/lib/saved-signature")>()), readSavedSignature: read, writeSavedSignature: write }));
vi.mock("@/shared/ui/signature-pad", async (original) => ({
  ...(await original<typeof import("@/shared/ui/signature-pad")>()),
  SignaturePad: ({ onChange }: { onChange: (v: unknown) => void }) => <button type="button" onClick={() => onChange(DRAWN)}>ارسم بيدك</button>,
}));
import { SavedSignatureError } from "@/shared/lib/saved-signature";
import { SignaturePanel } from "./signature-panel";
const DRAWN = [[[0.2, 0.2], [0.4, 0.4]]];
const SAVED = [[[0.1, 0.1], [0.9, 0.9]]] as Array<Array<[number, number]>>;
beforeEach(() => { read.mockReset(); write.mockReset(); });

it("lets a user without a saved signature draw and save one, with the reason beside the disabled save", async () => {
  write.mockResolvedValue({ revision: 1, has_signature: true });
  render(<SignaturePanel />);
  expect(screen.getByText("لا يوجد توقيع محفوظ.")).toBeInTheDocument();
  await userEvent.click(screen.getByRole("button", { name: "رسم توقيعي" }));
  expect(screen.getByRole("button", { name: "حفظ التوقيع" })).toBeDisabled();
  expect(screen.getByText("ارسم توقيعك في المربع لتفعيل الحفظ.")).toBeInTheDocument();
  await userEvent.click(screen.getByRole("button", { name: "ارسم بيدك" }));
  await userEvent.click(screen.getByRole("button", { name: "حفظ التوقيع" }));
  expect(write).toHaveBeenCalledWith(DRAWN, 0);
  expect(await screen.findByText("تم حفظ توقيعك.")).toBeInTheDocument();
  expect(screen.getByRole("img", { name: "توقيعك المحفوظ" })).toBeInTheDocument();
});

it("deletes the saved signature only after confirmation, with the checked revision", async () => {
  write.mockResolvedValue({ revision: 5, has_signature: false });
  render(<SignaturePanel initialRevision={4} initialStrokes={SAVED} />);
  await userEvent.click(screen.getByRole("button", { name: "حذف التوقيع" }));
  expect(write).not.toHaveBeenCalled();
  expect(screen.getByText(/المحاضر التي وقّعتها لا تتأثر/)).toBeInTheDocument();
  await userEvent.click(screen.getByRole("button", { name: "تأكيد الحذف" }));
  expect(write).toHaveBeenCalledWith(null, 4);
  expect(await screen.findByText("تم حذف توقيعك المحفوظ.")).toBeInTheDocument();
  expect(screen.getByText("لا يوجد توقيع محفوظ.")).toBeInTheDocument();
});

it("stops editing after a conflict until the saved signature is reloaded", async () => {
  write.mockRejectedValue(new SavedSignatureError("تغيّر توقيعك المحفوظ في صفحة أخرى؛ أعد تحميله قبل التعديل", true));
  read.mockResolvedValue({ revision: 7, has_signature: true, strokes: SAVED });
  render(<SignaturePanel initialRevision={4} initialStrokes={SAVED} />);
  await userEvent.click(screen.getByRole("button", { name: "تغيير التوقيع" }));
  await userEvent.click(screen.getByRole("button", { name: "ارسم بيدك" }));
  await userEvent.click(screen.getByRole("button", { name: "حفظ التوقيع" }));
  expect(await screen.findByRole("alert")).toHaveTextContent("تغيّر توقيعك المحفوظ");
  expect(screen.getByRole("button", { name: "حفظ التوقيع" })).toBeDisabled();
  await userEvent.click(screen.getByRole("button", { name: "إعادة تحميل التوقيع" }));
  expect(await screen.findByRole("button", { name: "تغيير التوقيع" })).toBeEnabled();
});

it("keeps the drawing when a save is refused for a reason that does not need a reload", async () => {
  write.mockRejectedValue(new SavedSignatureError("بيانات التوقيع أكبر من الحد المسموح.", false));
  render(<SignaturePanel />);
  await userEvent.click(screen.getByRole("button", { name: "رسم توقيعي" }));
  await userEvent.click(screen.getByRole("button", { name: "ارسم بيدك" }));
  await userEvent.click(screen.getByRole("button", { name: "حفظ التوقيع" }));
  expect(await screen.findByRole("alert")).toHaveTextContent("أكبر من الحد");
  expect(screen.getByRole("button", { name: "حفظ التوقيع" })).toBeEnabled();
});
