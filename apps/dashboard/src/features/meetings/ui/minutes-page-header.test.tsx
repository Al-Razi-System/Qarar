import { render, screen } from "@testing-library/react";
import { expect, it, vi } from "vitest";
import { MinutesPageHeader } from "./minutes-page-header";
import type { MeetingDetail, MeetingMinutes } from "../model/meeting";

vi.mock("next/link", () => ({ default: ({ href, children, ...rest }: { href: string; children: React.ReactNode }) => <a href={href} {...rest}>{children}</a> }));

const meeting = { id: "m1", meeting_no: "MTG-2026-000002", title_ar: "الاجتماع الدوري السادس لمجلس جامعة الرازي", status: "waiting_for_approval", scheduled_date: "2026-12-07", governance_unit_name_ar: "مجلس جامعة الرازي" } as MeetingDetail;
const approvals = (signed: number, total: number) => Array.from({ length: total }, (_, index) => ({ id: `a${index}`, approval_status: index < signed ? "approved" : "pending", updated_at: "x" }));

it("names the meeting once, with its reference, council and day, and where the minutes stand", () => {
  render(<MinutesPageHeader meeting={meeting} minutes={{ status: "ready_for_approval", approvals: approvals(6, 13) } as MeetingMinutes} lastUpdatedAt={null} refreshing={false} onRefresh={vi.fn()} />);
  expect(screen.getByRole("heading", { level: 1, name: "الاجتماع الدوري السادس لمجلس جامعة الرازي" })).toBeInTheDocument();
  expect(screen.getByText(/MTG-2026-000002/)).toHaveTextContent("مجلس جامعة الرازي");
  expect(screen.getByText(/MTG-2026-000002/)).toHaveTextContent("2026");
  expect(screen.getByText("بانتظار توقيعات الحاضرين")).toBeInTheDocument();
  const rail = screen.getByRole("list", { name: "مسار المحضر" });
  expect(rail).toHaveTextContent("إعداد المسودة");
  expect(rail).toHaveTextContent("وقّع 6 من 13");
  expect(screen.getByRole("link", { name: /الاجتماعات/ })).toHaveAttribute("href", "/admin/meetings");
  expect(screen.getByRole("button", { name: "تحديث الآن" })).toBeEnabled();
  expect(document.body).not.toHaveTextContent(/waiting_for_approval|ready_for_approval/);
});

it("shows a closed meeting as a final record without the live refresh", () => {
  render(<MinutesPageHeader meeting={{ ...meeting, status: "closed" }} minutes={{ status: "approved", approved_at: "2026-12-09T10:00:00Z", approval_basis: "chair_before_all_signatures", approvals: approvals(8, 13) } as MeetingMinutes} lastUpdatedAt={null} refreshing={false} onRefresh={vi.fn()} />);
  expect(screen.getByText("محضر معتمد")).toBeInTheDocument();
  expect(screen.getByRole("list", { name: "مسار المحضر" })).toHaveTextContent("باعتماد رئيس المجلس");
  expect(screen.queryByRole("button", { name: "تحديث الآن" })).toBeNull();
});

it("shows drafting as the current step before the minutes are sent", () => {
  render(<MinutesPageHeader meeting={{ ...meeting, status: "waiting_for_minutes" }} minutes={{ status: "draft" } as MeetingMinutes} lastUpdatedAt={null} refreshing onRefresh={vi.fn()} />);
  expect(screen.getByText("قيد إعداد المحضر")).toBeInTheDocument();
  expect(screen.getByRole("button", { name: "تحديث الآن" })).toBeDisabled();
});
