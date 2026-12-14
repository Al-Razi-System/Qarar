import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";
import { LiveTopicDialog } from "./live-topic-dialog";

const eligible = [
  { id: "t1", topic_no: "TOP-1", title_ar: "اعتماد الخطة الدراسية", current_step: "اعتماد مجلس الكلية" },
  { id: "t2", topic_no: "TOP-2", title_ar: "تعديل اللائحة", current_step: null },
];
const props = () => ({ beforeApproval: false, pending: false, error: null, onClose: vi.fn(), onSubmit: vi.fn(), onSearch: vi.fn(async () => eligible) });

describe("LiveTopicDialog", () => {
  it("opens on the governed kind and adds the picked eligible topic", async () => {
    const p = props();
    const user = userEvent.setup();
    render(<LiveTopicDialog {...p} />);
    const add = screen.getByRole("button", { name: "إضافة الموضوع" }) as HTMLButtonElement;
    expect(add.disabled).toBe(true);
    await user.click(await screen.findByRole("button", { name: /تعديل اللائحة/ }));
    expect(add.disabled).toBe(false);
    await user.click(add);
    expect(p.onSubmit).toHaveBeenCalledWith({ kind: "governed", topicId: "t2" });
  });
  it("searches as the chair types and explains an empty result", async () => {
    const p = { ...props(), onSearch: vi.fn(async (query: string) => (query ? [] : eligible)) };
    const user = userEvent.setup();
    render(<LiveTopicDialog {...p} />);
    await screen.findByRole("button", { name: /اعتماد الخطة/ });
    await user.type(screen.getByLabelText("ابحث في المواضيع المؤهلة"), "غير موجود");
    await waitFor(() => expect(p.onSearch).toHaveBeenLastCalledWith("غير موجود"));
    expect(await screen.findByText(/لا توجد مواضيع مؤهلة/)).toBeTruthy();
  });
  it("shows a failed search in place", async () => {
    const p = { ...props(), onSearch: vi.fn(async () => { throw new Error("إضافة المواضيع أثناء الاجتماع من اختصاص رئيس المجلس ومقرره."); }) };
    render(<LiveTopicDialog {...p} />);
    expect(await screen.findByText(/من اختصاص رئيس المجلس/)).toBeTruthy();
  });
  it("writes a direct topic: five characters at least, the voting choice and one receipt", async () => {
    const p = props();
    const user = userEvent.setup();
    render(<LiveTopicDialog {...p} />);
    await user.click(screen.getByRole("radio", { name: "موضوع مباشر" }));
    const add = screen.getByRole("button", { name: "إضافة الموضوع" }) as HTMLButtonElement;
    await user.type(screen.getByLabelText("عنوان الموضوع"), "موضو");
    expect(add.disabled).toBe(true);
    await user.type(screen.getByLabelText("عنوان الموضوع"), "ع طارئ  ");
    await user.click(screen.getByLabelText("يتطلب تصويت المجلس"));
    await user.click(add);
    expect(p.onSubmit).toHaveBeenCalledWith(expect.objectContaining({ kind: "direct", title: "موضوع طارئ", requiresVoting: true, description: "" }));
    expect(p.onSubmit.mock.calls[0][0].requestId).toMatch(/^[0-9a-f-]{36}$/);
  });
  it("says whether the topic enters the agenda before its approval, and shows a server failure in place", () => {
    const p = props();
    const { rerender } = render(<LiveTopicDialog {...p} beforeApproval />);
    expect(screen.getByText(/قبل إقراره/)).toBeTruthy();
    rerender(<LiveTopicDialog {...p} error="تُضاف المواضيع أثناء انعقاد الاجتماع فقط." />);
    expect(screen.getByText("تُضاف المواضيع أثناء انعقاد الاجتماع فقط.")).toBeTruthy();
  });
});
