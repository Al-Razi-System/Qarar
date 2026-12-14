import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";
import { LiveTopicDialog } from "./live-topic-dialog";

const props = { beforeApproval: false, pending: false, error: null, onClose: vi.fn(), onSubmit: vi.fn() };

describe("LiveTopicDialog", () => {
  it("keeps the add button off until the title has five characters", async () => {
    const user = userEvent.setup();
    render(<LiveTopicDialog {...props} />);
    const add = screen.getByRole("button", { name: "إضافة الموضوع" }) as HTMLButtonElement;
    expect(add.disabled).toBe(true);
    await user.type(screen.getByLabelText("عنوان الموضوع"), "موضو");
    expect(add.disabled).toBe(true);
    await user.type(screen.getByLabelText("عنوان الموضوع"), "ع");
    expect(add.disabled).toBe(false);
  });
  it("submits the trimmed text, the voting choice and one receipt", async () => {
    const onSubmit = vi.fn();
    const user = userEvent.setup();
    render(<LiveTopicDialog {...props} onSubmit={onSubmit} />);
    await user.type(screen.getByLabelText("عنوان الموضوع"), "  موضوع طارئ  ");
    await user.click(screen.getByLabelText("يتطلب تصويت المجلس"));
    await user.click(screen.getByRole("button", { name: "إضافة الموضوع" }));
    expect(onSubmit).toHaveBeenCalledWith(expect.objectContaining({ title: "موضوع طارئ", requiresVoting: true, description: "" }));
    expect(onSubmit.mock.calls[0][0].requestId).toMatch(/^[0-9a-f-]{36}$/);
  });
  it("says whether the topic enters the agenda before its approval, and shows a server failure in place", () => {
    const { rerender } = render(<LiveTopicDialog {...props} beforeApproval />);
    expect(screen.getByText(/قبل إقراره/)).toBeTruthy();
    rerender(<LiveTopicDialog {...props} error="تُضاف المواضيع أثناء انعقاد الاجتماع فقط." />);
    expect(screen.getByText("تُضاف المواضيع أثناء انعقاد الاجتماع فقط.")).toBeTruthy();
  });
});
