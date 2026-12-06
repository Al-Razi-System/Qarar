import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { OpeningItemsList } from "./opening-items-list";
import type { OpeningItem } from "../model/agenda-structure";

const items: OpeningItem[] = [
  { key: "agenda_approval", order: 1, status: "done", title_ar: "قراءة وإقرار جدول الأعمال", completed_by_name_ar: "رئيس المجلس" },
  { key: "previous_minutes_approval", order: 2, status: "in_discussion", title_ar: "قراءة وإقرار محضر الاجتماع السابق" },
  { key: "previous_decisions_follow_up", order: 3, status: "pending", title_ar: "متابعة تنفيذ القرارات السابقة" },
];

describe("OpeningItemsList", () => {
  it("is read-only: shows who approved, what is under discussion and what waits", () => {
    render(<OpeningItemsList items={items} />);
    expect(screen.getByText("أُقرّ بواسطة رئيس المجلس")).toBeTruthy();
    expect(screen.getByText("قيد المناقشة")).toBeTruthy();
    expect(screen.getByText("بانتظار الإقرار")).toBeTruthy();
    expect(screen.queryByRole("button")).toBeNull();
  });
});
