import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, describe, expect, it, vi } from "vitest";

const { meetingRpc } = vi.hoisted(() => ({ meetingRpc: vi.fn() }));
vi.mock("../api/meetings-client", () => ({ meetingRpc }));
import { AssignmentReleasePanel, type AssignmentRelease } from "./assignment-release-panel";

const held = (patch: Partial<AssignmentRelease> = {}): AssignmentRelease => ({
  held_count: 3, sent_count: 0, minutes_approved: true, viewer_is_chair: true, can_release: true, blocked_reason: null, ...patch,
});
afterEach(() => vi.clearAllMocks());

describe("AssignmentReleasePanel", () => {
  it("lets the chair send the held assignments once, and says what was sent", async () => {
    let release!: (value: AssignmentRelease) => void;
    meetingRpc.mockImplementation((contract: string) => contract === "get_meeting_assignment_release_v2"
      ? Promise.resolve(held())
      : new Promise((resolve) => { release = resolve; }));
    render(<AssignmentReleasePanel meetingId="m" />);
    const send = await screen.findByRole("button", { name: "إرسال التكاليف لجهات التنفيذ" });
    expect(screen.getByText(/3 تكليفاً معتمداً في الجلسة لم يُرسل بعد/)).toBeInTheDocument();
    await userEvent.click(send);
    expect(screen.getByRole("button", { name: /جارٍ الإرسال/ })).toBeDisabled();
    await userEvent.click(screen.getByRole("button", { name: /جارٍ الإرسال/ }));
    expect(meetingRpc).toHaveBeenCalledWith("release_meeting_assignments_v2", { p_meeting_id: "m" });
    expect(meetingRpc.mock.calls.filter(([contract]) => contract === "release_meeting_assignments_v2")).toHaveLength(1);
    release(held({ held_count: 0, sent_count: 3, can_release: false, released_count: 3 }));
    expect(await screen.findByText("أُرسل 3 تكليفاً إلى جهات التنفيذ، ووصل كل مكلَّف إشعار بمهمته.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "إرسال التكاليف لجهات التنفيذ" })).not.toBeInTheDocument();
  });

  it("explains beside the action why it is unavailable", async () => {
    meetingRpc.mockResolvedValue(held({ minutes_approved: false, can_release: false, blocked_reason: "تُرسل التكاليف إلى جهات التنفيذ بعد اعتماد المحضر." }));
    render(<AssignmentReleasePanel meetingId="m" />);
    expect(await screen.findByRole("button", { name: "إرسال التكاليف لجهات التنفيذ" })).toBeDisabled();
    expect(screen.getByText("تُرسل التكاليف إلى جهات التنفيذ بعد اعتماد المحضر.")).toBeInTheDocument();
  });

  it("does not offer the action to a non-chair, and shows a failed send in place", async () => {
    meetingRpc.mockResolvedValueOnce(held({ viewer_is_chair: false, can_release: false, blocked_reason: "إرسال التكاليف إلى جهات التنفيذ صلاحية رئيس المجلس." }));
    const view = render(<AssignmentReleasePanel meetingId="m" />);
    expect(await screen.findByText("إرسال التكاليف إلى جهات التنفيذ صلاحية رئيس المجلس.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "إرسال التكاليف لجهات التنفيذ" })).not.toBeInTheDocument();
    view.unmount();

    meetingRpc.mockImplementation((contract: string) => contract === "get_meeting_assignment_release_v2"
      ? Promise.resolve(held()) : Promise.reject(new Error("تعذر الإرسال لسبب في الخادم.")));
    render(<AssignmentReleasePanel meetingId="m" />);
    await userEvent.click(await screen.findByRole("button", { name: "إرسال التكاليف لجهات التنفيذ" }));
    expect(await screen.findByText("تعذر الإرسال لسبب في الخادم.")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "إرسال التكاليف لجهات التنفيذ" })).toBeEnabled();
  });

  it("shows nothing for a meeting without assignments", async () => {
    meetingRpc.mockResolvedValue(held({ held_count: 0, sent_count: 0, can_release: false }));
    const view = render(<AssignmentReleasePanel meetingId="m" />);
    await Promise.resolve();
    expect(view.container).toBeEmptyDOMElement();
  });
});
