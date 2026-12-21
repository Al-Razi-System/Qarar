import { cleanup, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, expect, it, vi } from "vitest";
import { AgendaCandidateCard } from "./submitted-agenda-suggestions";

afterEach(cleanup);

it("offers a checkbox named after the topic when the list is in selection mode", async () => {
  const onToggle = vi.fn();
  render(<AgendaCandidateCard item={{ id: "t1", topic_no: "TOP-2026-000075", title_ar: "تسجيل عنوان رسالة أيمن" } as never} busy={false} onReview={vi.fn()} selected={false} onToggle={onToggle} />);
  const box = screen.getByRole("checkbox", { name: "تحديد TOP-2026-000075 تسجيل عنوان رسالة أيمن" });
  await userEvent.click(box);
  expect(onToggle).toHaveBeenCalledWith("t1");
});
