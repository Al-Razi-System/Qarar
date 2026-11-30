// @vitest-environment jsdom
import { cleanup, render, screen, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { RoomTopBar } from "./room-top-bar";
import { QuorumDecisionGate } from "../quorum-decision-gate";
import type { LiveMeetingSession } from "../../model/live-meeting";

const session = (continuation: { reason: string } | null = null): LiveMeetingSession => ({
  viewer: { user_id: "u1", full_name_ar: "الرئيس", mode: "chair", is_roster_member: false, can_manage_session: true, can_operate_attendance: true,
    can_create_checkin: true, can_verify_attendance: true, can_lock_attendance: true, can_record_proceedings: false, can_manage_voting: true,
    can_complete_session: true, can_self_check_in: false, can_vote: true },
  meeting: { id: "m", title_ar: "الاجتماع الأول لمجلس الأمناء", status: "in_progress", updated_at: "2026-11-30T08:00:00Z", attendance_locked: true, quorum_continuation: continuation as never },
  attendance: [], my_attendance: null,
  quorum: { eligible_members: 10, present_members: 3, actual_percentage: 30, required_percentage: 51, quorum_status: "not_met" },
  open_voting_rounds: [],
});

afterEach(cleanup);
describe("the chair's room header", () => {
  it("carries the room's sections and the below-quorum reason, so nothing else stacks above the cockpit", () => {
    render(<RoomTopBar session={session({ reason: "اجتماع طارئ يجب تنفيذه" })} dark={false} onToggleTheme={vi.fn()}
      sections={<nav aria-label="أقسام غرفة الاجتماع"><button type="button">جدول الأعمال والتصويت</button></nav>}
      continuationReason="اجتماع طارئ يجب تنفيذه" />);
    const header = screen.getByRole("banner");
    expect(within(header).getByRole("navigation", { name: "أقسام غرفة الاجتماع" })).toBeVisible();
    expect(within(header).getByText(/يُعقد بنصاب غير مكتمل بقرار رئيس المجلس.*اجتماع طارئ يجب تنفيذه/)).toBeVisible();
  });
  it("leaves the recorded continuation to the header instead of a banner across the room", () => {
    const { container } = render(<QuorumDecisionGate session={session({ reason: "اجتماع طارئ يجب تنفيذه" })} busy={false} onChoose={vi.fn()} showContinuation={false} />);
    expect(container).toBeEmptyDOMElement();
  });
  it("keeps the full notice where the header does not carry it", () => {
    render(<QuorumDecisionGate session={session({ reason: "اجتماع طارئ يجب تنفيذه" })} busy={false} onChoose={vi.fn()} />);
    expect(screen.getByText(/انعقد هذا الاجتماع واتُخذت قراراته بنصاب غير مكتمل/)).toBeVisible();
  });
});
