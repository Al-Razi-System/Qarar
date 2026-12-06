import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, expect, it, vi } from "vitest";

vi.mock("@/shared/ui/self-avatar", () => ({ SelfAvatar: ({ name }: { name: string }) => <span>صورة {name}</span> }));
import { ManagedUserAvatarDialog } from "./managed-user-avatar-dialog";

const fetchMock = vi.fn();
const user = { id: "76000000-0000-0000-0000-000000000012", full_name_ar: "المستخدم المستهدف" };
beforeEach(() => { fetchMock.mockReset(); vi.stubGlobal("fetch", fetchMock); });

it("loads metadata, saves a selected image and confirms success in place", async () => {
  fetchMock.mockResolvedValueOnce(Response.json({ user_id: user.id, revision: 2, has_image: false }))
    .mockResolvedValueOnce(Response.json({ saved: true, user_id: user.id, revision: 3, has_image: true }));
  render(<ManagedUserAvatarDialog user={user} onClose={() => {}} />);
  await screen.findByText("PNG أو JPEG، حتى 2 ميجابايت.");
  fireEvent.change(screen.getByLabelText("اختيار صورة المستخدم"), { target: { files: [new File(["x"], "a.png", { type: "image/png" })] } });
  fireEvent.click(screen.getByRole("button", { name: "حفظ الصورة" }));
  await screen.findByText("تم حفظ صورة المستخدم.");
  expect(fetchMock.mock.calls[1][0]).toBe(`/api/admin/users/${user.id}/avatar`);
  expect(fetchMock.mock.calls[1][1].method).toBe("POST");
});

it("requires inline confirmation before removing an existing image", async () => {
  fetchMock.mockResolvedValueOnce(Response.json({ user_id: user.id, revision: 1, has_image: true }))
    .mockResolvedValueOnce(Response.json({ saved: true, user_id: user.id, revision: 2, has_image: false }));
  render(<ManagedUserAvatarDialog user={user} onClose={() => {}} />);
  await screen.findByRole("button", { name: "إزالة الصورة" });
  fireEvent.click(screen.getByRole("button", { name: "إزالة الصورة" }));
  expect(fetchMock).toHaveBeenCalledTimes(1);
  fireEvent.click(screen.getByRole("button", { name: "تأكيد الإزالة" }));
  await screen.findByText("تمت إزالة صورة المستخدم.");
  expect(fetchMock.mock.calls[1][1].method).toBe("DELETE");
});

it("blocks another mutation after an uncertain conflict until metadata is reloaded", async () => {
  fetchMock.mockResolvedValueOnce(Response.json({ user_id: user.id, revision: 1, has_image: false }))
    .mockResolvedValueOnce(Response.json({ message: "تغيرت الصورة", traceId: "trace" }, { status: 409 }))
    .mockResolvedValueOnce(Response.json({ user_id: user.id, revision: 2, has_image: true }));
  render(<ManagedUserAvatarDialog user={user} onClose={() => {}} />);
  await screen.findByText("PNG أو JPEG، حتى 2 ميجابايت.");
  fireEvent.change(screen.getByLabelText("اختيار صورة المستخدم"), { target: { files: [new File(["x"], "a.png", { type: "image/png" })] } });
  fireEvent.click(screen.getByRole("button", { name: "حفظ الصورة" }));
  await screen.findByRole("button", { name: "إعادة تحميل الصورة" });
  expect(screen.getByRole("button", { name: "حفظ الصورة" })).toBeDisabled();
  fireEvent.click(screen.getByRole("button", { name: "إعادة تحميل الصورة" }));
  await waitFor(() => expect(screen.queryByRole("button", { name: "إعادة تحميل الصورة" })).not.toBeInTheDocument());
});
