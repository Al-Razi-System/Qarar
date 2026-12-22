import { act, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { LiveMeetingRoom } from "./live-meeting-room";

const { liveMeetingRpc } = vi.hoisted(() => ({ liveMeetingRpc: vi.fn() }));

vi.mock("next/navigation", () => ({ useRouter: () => ({ push: vi.fn(), replace: vi.fn() }) }));
vi.mock("../api/live-meeting-client", () => ({ liveMeetingRpc }));
vi.mock("@/features/topics/api/topics-client", () => ({ topicsRpc: vi.fn(async (contract: string) => contract === "get_topic_meeting_history" ? [] : null) }));

/** The room reads one snapshot; tests describe each section by its original contract and this assembles them. */
function snapshotOf(handler: (contract: string, params?: unknown) => unknown) {
  return async (contract: string, params?: unknown) => {
    if (contract !== "get_meeting_room_snapshot_v2") return handler(contract, params);
    const read = (name: string) => Promise.resolve(handler(name, params));
    const [session, detail, my_votes, decisions, rounds, attachments, pending_rejections, timers, referrals, assignments] = await Promise.all([
      "get_meeting_session_detail", "get_meeting_detail", "get_my_open_votes", "list_meeting_decisions", "list_meeting_voting_rounds",
      "list_meeting_topic_attachments", "list_pending_rejected_vote_resolutions", "list_meeting_item_timers_v2",
      "list_meeting_referrals_v2", "list_meeting_assignments_v2",
    ].map(read));
    const structure = await read("get_meeting_agenda_structure_v2");
    return { session, detail, my_votes, decisions, rounds, attachments, pending_rejections, timers, referrals, assignments, ...(structure && !Array.isArray(structure) ? { structure } : {}), failed_sections: [] };
  };
}

describe("LiveMeetingRoom polling", () => {
  afterEach(() => {
    vi.useRealTimers();
    vi.clearAllMocks();
    vi.unstubAllGlobals();
  });

  it("pauses the heavy room refresh while the tab is hidden and refreshes on return", async () => {
    vi.useFakeTimers();
    let visibility: DocumentVisibilityState = "hidden";
    vi.spyOn(document, "visibilityState", "get").mockImplementation(() => visibility);
    liveMeetingRpc.mockImplementation(() => new Promise(() => undefined));

    const view = render(<LiveMeetingRoom meetingId="00000000-0000-0000-0000-000000000001" />);
    await act(async () => Promise.resolve());
    expect(liveMeetingRpc).not.toHaveBeenCalled();

    visibility = "visible";
    await act(async () => { document.dispatchEvent(new Event("visibilitychange")); });
    expect(liveMeetingRpc).toHaveBeenCalledTimes(1);

    view.unmount();
  });

  it("does not start another refresh batch while the current batch is pending", async () => {
    vi.useFakeTimers();
    liveMeetingRpc.mockImplementation(() => new Promise(() => undefined));

    const view = render(<LiveMeetingRoom meetingId="00000000-0000-0000-0000-000000000001" />);
    await act(async () => Promise.resolve());
    expect(liveMeetingRpc).toHaveBeenCalledTimes(1);

    await act(async () => { await vi.advanceTimersByTimeAsync(30_000); });
    expect(liveMeetingRpc).toHaveBeenCalledTimes(1);

    view.unmount();
  });

  it("does not lose a room change that arrives while an older refresh is pending", async () => {
    vi.useFakeTimers();
    class Source extends EventTarget {
      static current: Source;
      close = vi.fn(); onerror = null;
      constructor() { super(); Source.current = this; }
    }
    vi.stubGlobal("EventSource", Source);
    let detailReads = 0;
    let timerReads = 0;
    let releaseOlderRefresh!: () => void;
    const session = { viewer: { user_id: "member", full_name_ar: "عضو", mode: "member" }, meeting: { id: "m", title_ar: "اجتماع", status: "in_progress", attendance_locked: true }, attendance: [], my_attendance: null, quorum: { quorum_status: "met" }, open_voting_rounds: [] };
    liveMeetingRpc.mockImplementation(snapshotOf(async (contract: string) => {
      if (contract === "get_meeting_session_detail") return session;
      if (contract === "get_meeting_detail") { detailReads++; return { agenda_items: [] }; }
      if (contract === "list_meeting_item_timers_v2") {
        if (++timerReads === 2) await new Promise<void>(resolve => { releaseOlderRefresh = resolve; });
        return { server_now: new Date().toISOString(), timers: [] };
      }
      if (contract === "list_meeting_referrals_v2") return { referrals: [], destinations: [] };
      if (contract === "list_meeting_assignments_v2") return { assignments: [], viewer: {}, options: null };
      if (contract === "list_meeting_member_profiles_v2") return { members: [], mobile_visible: false };
      return [];
    }));

    const view = render(<LiveMeetingRoom meetingId="m" />);
    await act(async () => Promise.resolve());
    await act(async () => { await vi.advanceTimersByTimeAsync(30_000); });
    expect(detailReads).toBe(2);
    await act(async () => {
      Source.current.dispatchEvent(new MessageEvent("room", { data: JSON.stringify({ revision: 1, scope: "room" }) }));
    });
    expect(detailReads).toBe(2);
    await act(async () => { releaseOlderRefresh(); await Promise.resolve(); });
    expect(detailReads).toBe(3);
    view.unmount();
  });

  it("updates participation even while a full room refresh is blocked", async () => {
    vi.useFakeTimers();
    class Source extends EventTarget {
      static current: Source;
      close = vi.fn(); onerror = null;
      constructor() { super(); Source.current = this; }
    }
    vi.stubGlobal("EventSource", Source);
    let timerReads = 0; let release!: () => void;
    const session = { viewer: { user_id: "chair", full_name_ar: "الرئيس", mode: "chair", can_manage_session: true, can_manage_voting: true }, meeting: { id: "m", title_ar: "اجتماع التزامن", status: "in_progress", attendance_locked: true }, attendance: [], my_attendance: null, quorum: { quorum_status: "met" }, open_voting_rounds: [] };
    liveMeetingRpc.mockImplementation(snapshotOf(async (contract: string) => {
      if (contract === "get_meeting_session_detail") return session;
      if (contract === "get_meeting_detail") return { agenda_items: [{ id: "a", agenda_order: 1, agenda_status: "discussed", requires_voting: true, topic: { id: "t", title_ar: "الخطة" } }] };
      if (contract === "list_meeting_item_timers_v2") {
        if (++timerReads === 2) await new Promise<void>(resolve => { release = resolve; });
        return { server_now: new Date().toISOString(), timers: [] };
      }
      if (contract === "list_meeting_referrals_v2") return { referrals: [], destinations: [] };
      if (contract === "list_meeting_assignments_v2") return { assignments: [], viewer: {}, options: null };
      if (contract === "list_meeting_member_profiles_v2") return { members: [], mobile_visible: false };
      return [];
    }));
    const view = render(<LiveMeetingRoom meetingId="m" />);
    await act(async () => { await Promise.resolve(); });
    await act(async () => { await vi.advanceTimersByTimeAsync(10_000); });
    expect(timerReads).toBe(2);
    await act(async () => { Source.current.dispatchEvent(new MessageEvent("voting", { data: JSON.stringify({ rounds: [{ id: "r", agenda_item_id: "a", status: "open", eligible_voter_count: 3, votes_cast_count: 2 }], votes: [] }) })); });
    expect(screen.getByRole("button", { name: "إغلاق التصويت واحتساب النتيجة" })).toBeDisabled();
    expect(screen.getByText("بانتظار تصويت 1 من الأعضاء المؤهلين قبل الإغلاق.")).toBeInTheDocument();
    await act(async () => { Source.current.dispatchEvent(new MessageEvent("voting", { data: JSON.stringify({ rounds: [{ id: "r", agenda_item_id: "a", status: "open", eligible_voter_count: 3, votes_cast_count: 3 }], votes: [] }) })); });
    expect(screen.getByRole("button", { name: "إغلاق التصويت واحتساب النتيجة" })).toBeEnabled();
    expect(timerReads).toBe(2);
    await act(async () => { release(); }); view.unmount();
  });

  it("waits for an older poll and then refreshes again after a successful discussion mutation", async () => {
    vi.useFakeTimers();
    let detailReads = 0;
    let timerReads = 0;
    let releasePoll!: () => void;
    let discussed = false;
    const session = {
      viewer: { user_id: "chair", full_name_ar: "الرئيس", mode: "chair", can_manage_session: true, can_manage_voting: true, can_complete_session: true },
      meeting: { id: "m", title_ar: "اجتماع التزامن", status: "in_progress", attendance_locked: true },
      attendance: [], my_attendance: null, quorum: { eligible_members: 3, present_members: 3, quorum_status: "met" }, open_voting_rounds: [],
    };
    liveMeetingRpc.mockImplementation(snapshotOf(async (contract: string) => {
      if (contract === "get_meeting_session_detail") return session;
      if (contract === "get_meeting_detail") {
        detailReads++;
        return { agenda_items: [{ id: "a", agenda_order: 1, agenda_status: discussed ? "discussed" : "under_discussion", requires_voting: true, voting_available_now: true, topic: { id: "t", title_ar: "الخطة" } }] };
      }
      if (contract === "list_meeting_item_timers_v2") {
        if (++timerReads === 2) await new Promise<void>(resolve => { releasePoll = resolve; });
        return { server_now: new Date().toISOString(), timers: [] };
      }
      if (contract === "list_meeting_referrals_v2") return { referrals: [], destinations: [] };
      if (contract === "list_meeting_assignments_v2") return { assignments: [], viewer: {}, options: null };
      if (contract === "list_meeting_member_profiles_v2") return { members: [], mobile_visible: false };
      if (contract === "update_agenda_discussion") { discussed = true; return {}; }
      return [];
    }));
    const view = render(<LiveMeetingRoom meetingId="m" />);
    await act(async () => { await Promise.resolve(); });
    await act(async () => { await vi.advanceTimersByTimeAsync(10_000); });
    expect(detailReads).toBe(2);
    await act(async () => { fireEvent.click(screen.getByRole("button", { name: "إنهاء المناقشة والانتقال للتصويت" })); });
    expect(discussed).toBe(true);
    expect(detailReads).toBe(2);
    await act(async () => { releasePoll(); });
    expect(detailReads).toBe(3);
    expect(screen.getByRole("button", { name: "فتح التصويت للأعضاء" })).toBeInTheDocument();
    view.unmount();
  });

  it("does not show a stale voting connection warning after every round has closed", async () => {
    class Source extends EventTarget {
      static current: Source;
      close = vi.fn(); onerror: (() => void) | null = null;
      constructor() { super(); Source.current = this; }
    }
    vi.stubGlobal("EventSource", Source);
    const session = { viewer: { user_id: "chair", full_name_ar: "الرئيس", mode: "chair", can_manage_session: true, can_manage_voting: true }, meeting: { id: "m", title_ar: "اجتماع", status: "in_progress", attendance_locked: true }, attendance: [], my_attendance: null, quorum: { quorum_status: "met" }, open_voting_rounds: [] };
    liveMeetingRpc.mockImplementation(snapshotOf(async (contract: string) => {
      if (contract === "get_meeting_session_detail") return session;
      if (contract === "get_meeting_detail") return { agenda_items: [{ id: "a", agenda_order: 1, agenda_status: "discussed", topic: { id: "t", title_ar: "الخطة" } }] };
      if (contract === "list_meeting_item_timers_v2") return { server_now: new Date().toISOString(), timers: [] };
      if (contract === "list_meeting_referrals_v2") return { referrals: [], destinations: [] };
      if (contract === "list_meeting_assignments_v2") return { assignments: [], viewer: {}, options: null };
      if (contract === "list_meeting_member_profiles_v2") return { members: [], mobile_visible: false };
      return [];
    }));
    const view = render(<LiveMeetingRoom meetingId="m" />);
    await act(async () => Promise.resolve());
    await act(async () => Source.current.onerror?.());
    expect(screen.queryByText(/انقطع تحديث التصويت/)).not.toBeInTheDocument();
    view.unmount();
  });

  it("keeps the room and any open window when the refresh pace changes (a vote closes), instead of reloading it in full", async () => {
    vi.useFakeTimers();
    let reads = 0;
    const base = { viewer: { user_id: "chair", full_name_ar: "الرئيس", mode: "chair", can_manage_session: true, can_manage_voting: true }, meeting: { id: "m", title_ar: "اجتماع", status: "in_progress", attendance_locked: true }, attendance: [], my_attendance: null, quorum: { quorum_status: "met" } };
    liveMeetingRpc.mockImplementation(async (contract: string, params?: unknown) => {
      if (contract === "get_meeting_room_snapshot_v2") {
        reads += 1;
        // The third read is the one the pace change starts: leave it pending, so a full reload would stay on screen.
        if (reads >= 3) return new Promise(() => undefined);
      }
      return snapshotOf(async (name: string) => {
        if (name === "get_meeting_session_detail") return { ...base, open_voting_rounds: reads === 1 ? [{ id: "r" }] : [] };
        if (name === "get_meeting_detail") return { agenda_items: [{ id: "a", agenda_order: 1, agenda_status: "discussed", topic: { id: "t", title_ar: "الخطة" } }] };
        if (name === "list_meeting_item_timers_v2") return { server_now: new Date().toISOString(), timers: [] };
        if (name === "list_meeting_referrals_v2") return { referrals: [], destinations: [] };
        if (name === "list_meeting_assignments_v2") return { assignments: [], viewer: {}, options: null };
        if (name === "list_meeting_member_profiles_v2") return { members: [], mobile_visible: false };
        return [];
      })(contract, params);
    });
    const view = render(<LiveMeetingRoom meetingId="m" />);
    for (let step = 0; step < 20 && screen.queryByText(/جارٍ تجهيز غرفة الاجتماع/); step += 1) await act(async () => { await vi.advanceTimersByTimeAsync(20); });
    expect(screen.queryByText(/جارٍ تجهيز غرفة الاجتماع/)).not.toBeInTheDocument();
    await act(async () => { await vi.advanceTimersByTimeAsync(3_100); });
    expect(reads).toBeGreaterThanOrEqual(3);
    expect(screen.queryByText(/جارٍ تجهيز غرفة الاجتماع/)).not.toBeInTheDocument();
    view.unmount();
  });

  async function renderOpening(agendaStatus: string) {
    vi.useFakeTimers();
    const calls: Array<{ contract: string; params: unknown }> = [];
    const opening = (statuses: string[]) => ["agenda_approval", "previous_minutes_approval", "previous_decisions_follow_up"].map((key, index) => ({
      key, order: index + 1, status: statuses[index] ?? "pending",
      title_ar: ["إقرار جدول الأعمال", "إقرار محضر الاجتماع السابق", "متابعة تنفيذ القرارات السابقة"][index],
    }));
    const session = { viewer: { user_id: "chair", full_name_ar: "الرئيس", mode: "chair", can_manage_session: true, can_manage_voting: true }, meeting: { id: "m", title_ar: "اجتماع", status: "in_progress", attendance_locked: true }, attendance: [], my_attendance: null, quorum: { quorum_status: "met" }, open_voting_rounds: [] };
    liveMeetingRpc.mockImplementation(snapshotOf(async (contract: string, params?: unknown) => {
      if (contract === "get_meeting_session_detail") return session;
      if (contract === "get_meeting_detail") return { agenda_items: [{ id: "a", agenda_order: 1, agenda_status: agendaStatus, topic: { id: "t", title_ar: "الخطة" } }] };
      if (contract === "get_meeting_agenda_structure_v2") return { domains: [], items: [], opening_items: opening([]), can_complete_opening: true };
      if (contract === "open_meeting_opening_item_v2") { calls.push({ contract, params }); return { domains: [], items: [], opening_items: opening(["in_discussion"]), can_complete_opening: true }; }
      if (contract === "get_meeting_opening_item_v2") return { item: { key: "agenda_approval", order: 1, status: "in_discussion" }, default_resolution_text: "أقرّ المجلس جدول الأعمال.", can_run: true, agenda: [] };
      if (contract === "list_meeting_item_timers_v2") return { server_now: new Date().toISOString(), timers: [] };
      if (contract === "list_meeting_referrals_v2") return { referrals: [], destinations: [] };
      if (contract === "list_meeting_assignments_v2") return { assignments: [], viewer: {}, options: null };
      if (contract === "list_meeting_member_profiles_v2") return { members: [], mobile_visible: false };
      return [];
    }));
    const view = render(<LiveMeetingRoom meetingId="m" />);
    await act(async () => { await Promise.resolve(); });
    await act(async () => { await vi.advanceTimersByTimeAsync(10); });
    return { view, calls };
  }

  it("shows the opening stage, not the topic panel, until the opening items are done, and lets the chair open one", async () => {
    const { view, calls } = await renderOpening("pending");
    expect(screen.getByRole("heading", { name: "أولاً: الافتتاح" })).toBeInTheDocument();
    expect(screen.queryByText(/البند 1 من/)).not.toBeInTheDocument();
    await act(async () => { fireEvent.click(screen.getByRole("button", { name: "فتح مناقشة جدول الأعمال" })); });
    expect(calls).toEqual([{ contract: "open_meeting_opening_item_v2", params: { p_meeting_id: "m", p_item_key: "agenda_approval" } }]);
    expect(screen.queryByRole("button", { name: "تسجيل الإقرار" })).not.toBeInTheDocument();
    view.unmount();
  });

  it("does not send a meeting whose topics already began back to the opening", async () => {
    const { view } = await renderOpening("under_discussion");
    expect(screen.queryByRole("button", { name: "فتح مناقشة جدول الأعمال" })).not.toBeInTheDocument();
    view.unmount();
  });
});
