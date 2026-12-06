import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";
import { OpeningItemsList } from "./opening-items-list";
import type { OpeningItem } from "../model/agenda-structure";

const items: OpeningItem[] = [
  { key: "agenda_approval", order: 1, status: "done", title_ar: "قراءة وإقرار جدول الأعمال", completed_by_name_ar: "رئيس المجلس" },
  { key: "previous_minutes_approval", order: 2, status: "pending", title_ar: "قراءة وإقرار محضر الاجتماع السابق" },
  { key: "previous_decisions_follow_up", order: 3, status: "pending", title_ar: "متابعة تنفيذ القرارات السابقة" },
];

describe("OpeningItemsList", () => {
  it("shows who approved a finished item and waits for the others", () => {
    render(<OpeningItemsList items={items} />);
    expect(screen.getByText("أُقرّ بواسطة رئيس المجلس")).toBeTruthy();
    expect(screen.getAllByText("بانتظار الإقرار")).toHaveLength(2);
    expect(screen.queryByRole("button")).toBeNull();
  });
  it("lets the chair record the approval of a pending item only", async () => {
    const onComplete = vi.fn();
    render(<OpeningItemsList items={items} onComplete={onComplete} />);
    const buttons = screen.getAllByRole("button", { name: "تسجيل الإقرار" });
    expect(buttons).toHaveLength(2);
    await userEvent.setup().click(buttons[0]);
    expect(onComplete).toHaveBeenCalledWith("previous_minutes_approval");
  });
  it("blocks a second click while one approval is being recorded and shows a failure in place", () => {
    render(<OpeningItemsList items={items} onComplete={vi.fn()} pendingKey="previous_minutes_approval" error="تُقرّ بنود الافتتاح أثناء انعقاد الاجتماع فقط." />);
    expect(screen.getByRole("alert").textContent).toContain("أثناء انعقاد الاجتماع فقط");
    screen.getAllByRole("button").forEach((button) => expect((button as HTMLButtonElement).disabled).toBe(true));
  });
});
