import { cleanup, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Topic } from "../model/topic-view";
import { TopicList } from "./topic-list";

afterEach(cleanup);

const topics = Array.from({ length: 20 }, (_, i) => ({
  id: `t-${i}`, topic_no: `TOP-2026-${String(i + 1).padStart(6, "0")}`, title_ar: `موضوع ${i + 1}`, status: "new", priority: "medium",
}) as Topic);

describe("TopicList pagination", () => {
  it("shows the range of the full total and moves between pages", async () => {
    const onPageChange = vi.fn();
    render(<TopicList topics={topics} total={53} page={0} pageSize={20} onPageChange={onPageChange} loading={false} title="الموضوعات" onSelect={vi.fn()} />);
    expect(screen.getByText("53 موضوع")).toBeInTheDocument();
    expect(screen.getByText("عرض 1–20 من 53")).toBeInTheDocument();
    expect(screen.getByText("صفحة 1 من 3")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "الصفحة السابقة" })).toBeDisabled();
    await userEvent.click(screen.getByRole("button", { name: "الصفحة التالية" }));
    expect(onPageChange).toHaveBeenCalledWith(1);
  });

  it("disables next on the last page and shows its partial range", () => {
    render(<TopicList topics={topics.slice(0, 13)} total={53} page={2} pageSize={20} onPageChange={vi.fn()} loading={false} title="الموضوعات" onSelect={vi.fn()} />);
    expect(screen.getByText("عرض 41–53 من 53")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "الصفحة التالية" })).toBeDisabled();
    expect(screen.getByRole("button", { name: "الصفحة السابقة" })).toBeEnabled();
  });

  it("hides the pager when everything fits on one page", () => {
    render(<TopicList topics={topics.slice(0, 5)} total={5} page={0} pageSize={20} onPageChange={vi.fn()} loading={false} title="الموضوعات" onSelect={vi.fn()} />);
    expect(screen.queryByRole("button", { name: "الصفحة التالية" })).toBeNull();
  });
});
