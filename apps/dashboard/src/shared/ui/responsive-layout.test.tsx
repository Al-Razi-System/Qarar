import { readdirSync, readFileSync } from "node:fs";
import path from "node:path";
import { render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { AttendanceVerificationRow } from "@/features/meetings/ui/attendance-verification-row";
import type { Attendance } from "@/features/meetings/model/live-meeting";
import { SegmentedControl } from "./segmented-control";

const root = path.resolve(process.cwd(), "src");
const read = (file: string) => readFileSync(path.join(root, file), "utf8");
const screens = readdirSync(root, { recursive: true, encoding: "utf8" }).filter((file) => file.endsWith(".tsx") && !/\.(test|stories)\.tsx$/.test(file)
  // No page renders this older regulations screen any more; only its own test does.
  && !file.endsWith("regulations-workspace.tsx"));

/** jsdom has no layout, so these guard the rules that keep screens inside a phone; e2e/layout-audit.spec.ts measures them. */
describe("responsive layout rules", () => {
  it("lets every grid cell shrink, so one long title cannot widen the page", () => {
    expect(read("app/globals.css")).toMatch(/:where\(\.grid\) > :where\(\*\) \{ min-width: 0; \}/);
  });

  it("turns every wide data table into labelled cards where it does not fit", () => {
    const wide = screens.flatMap((file) => [...read(file).matchAll(/<table className="([^"]*min-w-\[(\d+)px\][^"]*)"/g)].map((match) => ({ file, classes: match[1], width: Number(match[2]) })));
    expect(wide.length).toBeGreaterThan(3);
    for (const table of wide) {
      expect(table.classes, table.file).toContain("q-stack-table");
      // The stack rule applies below 960px of container width; a wider table would scroll sideways above it.
      expect(table.width, table.file).toBeLessThanOrEqual(960);
      expect(read(table.file), table.file).toMatch(/className="q-stack[ "]/);
      expect(read(table.file), table.file).toContain("data-label=");
    }
  });

  it("wraps the options of a segmented control instead of pushing them outside it", () => {
    render(<SegmentedControl label="العرض" value="a" onChange={vi.fn()} options={[{ value: "a", label: "للتنفيذ (0)" }, { value: "b", label: "أتابعها (0)" }]} />);
    expect(screen.getByRole("radiogroup")).toHaveClass("flex-wrap");
  });

  it("shows the member's full name in the attendance list, never a cut one", () => {
    const record = { id: "1", user_id: "u", full_name_ar: "أ.م.د. محمد صادق الأعور", status: "pending", check_in_method: null } as unknown as Attendance;
    render(<AttendanceVerificationRow record={record} busy={false} isSelf={false} onVerify={vi.fn()} />);
    expect(screen.getByRole("heading", { name: "أ.م.د. محمد صادق الأعور" })).not.toHaveClass("truncate");
    expect(screen.getAllByRole("button")).toHaveLength(3);
  });
});
