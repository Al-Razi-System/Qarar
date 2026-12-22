"use client";

import { useCallback, useEffect, useEffectEvent, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { liveMeetingRpc } from "../api/live-meeting-client";
import { topicsRpc } from "@/features/topics/api/topics-client";
import { Badge } from "@/shared/ui/badge";
import { Button } from "@/shared/ui/button";
import { Dialog } from "@/shared/ui/dialog";
import { InlineMessage } from "@/shared/ui/inline-message";
import { cn } from "@/shared/lib/utils";
import type { AgendaDiscussionItem, AssignmentUserOption, Attendance, Decision, LiveMeetingSession, MeetingAssignment, MeetingAssignments, MeetingItemTimers, MeetingReferrals, NewAssignment, MemberProfiles, MyVote, Notice, PriorRouteRequest, TopicGovernanceHistory, TopicMeetingHistory, VotingRound, AssignmentPreview, AssignmentTargetSelection } from "../model/live-meeting";
import type { MeetingTopicAttachment } from "../model/meeting";
import { AttendanceQrDialog } from "./attendance-qr-dialog";
import { ChairAttendanceConsole } from "./chair-attendance-console";
import { QuorumDecisionGate } from "./quorum-decision-gate";
import { DecisionComposerDialog } from "./decision-composer-dialog";
import { MemberCheckInCard } from "./member-check-in-card";
import { AgendaWorkspace } from "./stage/agenda-workspace";
import { OpeningStage } from "./stage/opening-stage";
import { LiveTopicDialog, type EligibleTopic, type LiveTopicInput } from "./stage/live-topic-dialog";
import { isOpeningPhase, type AgendaStructure } from "../model/agenda-structure";
import type { DiscussionStatus } from "./stage/discussion-summary";
import { MemberVoteCard, type VoteValue } from "./stage/member-vote-card";
import { ReasonDialog } from "./stage/reason-dialog";
import { UnanimousDecisionDialog, type UnanimousOutcome } from "./stage/unanimous-decision-dialog";
import { ChairCloseVoteDialog, type ChairVoteAssignment } from "./stage/chair-close-vote-dialog";
import { NEW_ASSIGNMENT_KEY, type AssignmentActivity } from "./stage/item-assignments";
import { ReferralDialog } from "./stage/referral-dialog";
import { RejectedVoteResolutionDialog, type PendingRejectedVoteResolution } from "./rejected-vote-resolution-dialog";
import { RoomStage } from "./stage/room-stage";
import { RoomTopBar } from "./stage/room-top-bar";
import { useMeetingBroadcast } from "./stage/use-meeting-broadcast";
import { useRoomTheme } from "./stage/use-room-theme";
import { useLiveVoting } from "./use-live-voting";

type MeetingDetail = { agenda_items?: AgendaDiscussionItem[]; status_history?: Array<{ to_status: string; changed_at: string }> };

/** When the session was opened: the last move of the meeting into "in_progress". */
/** How often the room is still read while its channel reports every change. */
const ROOM_FALLBACK_MS = 30_000;

function sessionStartedAt(detail: MeetingDetail) {
  return [...(detail.status_history ?? [])].reverse().find((entry) => entry.to_status === "in_progress")?.changed_at ?? null;
}
type CheckInToken = { token: string; expires_at: string };
type RoomTab = "my-attendance" | "attendance" | "agenda";
/** An action that the minutes must explain, waiting for its reason. */
type ReasonRequest = { kind: "postpone"; item: AgendaDiscussionItem } | { kind: "manual-attendance"; record: Attendance };
type RoomSnapshot = {
  session: LiveMeetingSession; detail: MeetingDetail; my_votes: MyVote[]; decisions: Decision[]; rounds: VotingRound[];
  attachments: MeetingTopicAttachment[]; pending_rejections: PendingRejectedVoteResolutions;
  timers: MeetingItemTimers | null; referrals: MeetingReferrals | null; assignments: MeetingAssignments | null;
  structure?: AgendaStructure | null;
  failed_sections?: string[];
};
type PendingRejectedVoteResolutions = { items: PendingRejectedVoteResolution[]; can_resolve: boolean };

export function LiveMeetingRoom({ meetingId, publicCheckInOrigin }: { meetingId: string; publicCheckInOrigin?: string }) {
  // Every call names this room, so a successful write tells its other screens at once.
  function roomRpc<T>(contract: string, params: Record<string, unknown> = {}, options: { signal?: AbortSignal } = {}) {
    return liveMeetingRpc<T>(contract, params, { ...options, meetingId });
  }
  const router = useRouter();
  const theme = useRoomTheme();
  const roomRef = useRef<HTMLDivElement>(null);
  const [tab, setTab] = useState<RoomTab>("attendance");
  const [presenting, setPresenting] = useState(false);
  const [fullscreen, setFullscreen] = useState(false);
  const [assignments, setAssignments] = useState<MeetingAssignments | null>(null);
  const [assignmentsError, setAssignmentsError] = useState<string | null>(null);
  const [assignmentActivity, setAssignmentActivity] = useState<AssignmentActivity>({ key: null, errorKey: null, error: null });
  const [referrals, setReferrals] = useState<MeetingReferrals | null>(null);
  const [agendaStructure, setAgendaStructure] = useState<AgendaStructure | null>(null);
  const [openingActivity, setOpeningActivity] = useState<{ pendingKey: string | null; error: string | null }>({ pendingKey: null, error: null });
  const [referralItem, setReferralItem] = useState<AgendaDiscussionItem | null>(null);
  const [unanimousItem, setUnanimousItem] = useState<AgendaDiscussionItem | null>(null);
  const [earlyClose, setEarlyClose] = useState<{ item: AgendaDiscussionItem; round: VotingRound } | null>(null);
  const [topicDialog, setTopicDialog] = useState<{ pending: boolean; error: string | null } | null>(null);
  const [topicsVersion, setTopicsVersion] = useState(0);
  const [itemTimers, setItemTimers] = useState<{ data: MeetingItemTimers | null; clockOffsetMs: number }>({ data: null, clockOffsetMs: 0 });
  const [plannedState, setPlannedState] = useState<{ pendingItemId: string | null; errorItemId: string | null; error: string | null }>({ pendingItemId: null, errorItemId: null, error: null });
  const [downloadState, setDownloadState] = useState<{ pendingItemId: string | null; errorItemId: string | null; error: string | null }>({ pendingItemId: null, errorItemId: null, error: null });
  const [sessionRecord, setSession] = useState<LiveMeetingSession | null>(null);
  const [agenda, setAgenda] = useState<AgendaDiscussionItem[]>([]);
  const [startedAt, setStartedAt] = useState<string | null>(null);
  const [roomVotes, setMyVotes] = useState<MyVote[]>([]);
  const [decisions, setDecisions] = useState<Decision[]>([]);
  const [roomRounds, setRounds] = useState<VotingRound[]>([]);
  const [rejectedVoteResolutions, setRejectedVoteResolutions] = useState<PendingRejectedVoteResolution[]>([]);
  const [resolutionError, setResolutionError] = useState<string | null>(null);
  const voting = useLiveVoting(meetingId, sessionRecord?.meeting.status === "in_progress");
  const rounds = voting.snapshot?.rounds ?? roomRounds;
  const myVotes = voting.snapshot?.votes ?? roomVotes;
  const session = sessionRecord && voting.snapshot ? { ...sessionRecord, open_voting_rounds: rounds.filter(round => round.status === "open") } : sessionRecord;
  const [topicAttachments, setTopicAttachments] = useState<MeetingTopicAttachment[]>([]);
  const [topicHistory, setTopicHistory] = useState<Record<string, TopicGovernanceHistory>>({});
  const historyLoadedForMeeting = useRef<string | null>(null);
  // The member cards are reloaded only when the roster or someone's attendance changes.
  const profilesLoadedFor = useRef<string | null>(null);
  const [profiles, setProfiles] = useState<MemberProfiles | null>(null);
  const [profilesError, setProfilesError] = useState<string | null>(null);
  const loadInFlight = useRef(false);
  const loadFinished = useRef<Promise<void> | null>(null);
  const queuedRoomRefresh = useRef(false);
  const [notice, setNotice] = useState<Notice | null>(null);
  const [checkIn, setCheckIn] = useState<CheckInToken | null>(null);
  /** The decision dialog: drafting from an approved round, or editing a saved decision's text. */
  const [decisionDraft, setDecisionDraft] = useState<{ round: VotingRound | null; item: AgendaDiscussionItem; decision?: Decision } | null>(null);
  const [reasonRequest, setReasonRequest] = useState<ReasonRequest | null>(null);
  const [completeConfirmation, setCompleteConfirmation] = useState(false);
  const [loading, setLoading] = useState(true);
  const roomLoaded = useRef(false);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const refreshRoom = useEffectEvent((silent: boolean) => load(silent));
  const refreshRoomAfterSignal = useEffectEvent((silent: boolean) => load(silent, false, true));
  const votingStructure = voting.snapshot?.rounds.map(round => `${round.id}:${round.status}`).join("|") ?? null;
  const previousVotingStructure = useRef<string | null>(null);
  useEffect(() => {
    const previous = previousVotingStructure.current;
    previousVotingStructure.current = votingStructure;
    if (votingStructure !== null && previous !== null && previous !== votingStructure) void refreshRoomAfterSignal(true);
  }, [votingStructure]);
  // Another screen changed the room: read it again now, not at the next periodic read.
  useEffect(() => {
    if (voting.roomTick > 0) void refreshRoomAfterSignal(true);
  }, [voting.roomTick]);
  // While the channel is connected the periodic read is only a safety net.
  const refreshInterval = voting.connected ? ROOM_FALLBACK_MS : checkIn || session?.open_voting_rounds.length ? 3_000 : 10_000;

  useEffect(() => {
    let stopped = false;
    let timer: number | undefined;
    // Whether the room has ever loaded must outlive this effect: it restarts whenever the refresh pace changes
    // (a vote opens or closes, the live connection drops), and a local flag made every restart a full reload that
    // replaced the room with the loading screen and threw away what was being typed in an open window.
    let cycleRunning = false;
    const isVisible = () => document.visibilityState !== "hidden";
    async function refreshAfterCompletion() {
      if (stopped || cycleRunning || !isVisible()) return;
      cycleRunning = true;
      try {
        await refreshRoom(roomLoaded.current);
        roomLoaded.current = true;
      } finally {
        cycleRunning = false;
        if (!stopped && isVisible()) timer = window.setTimeout(() => void refreshAfterCompletion(), refreshInterval);
      }
    }
    function onVisibilityChange() {
      if (timer !== undefined) {
        window.clearTimeout(timer);
        timer = undefined;
      }
      if (isVisible()) void refreshAfterCompletion();
    }
    document.addEventListener("visibilitychange", onVisibilityChange);
    void refreshAfterCompletion();
    return () => {
      stopped = true;
      if (timer !== undefined) window.clearTimeout(timer);
      document.removeEventListener("visibilitychange", onVisibilityChange);
    };
  }, [meetingId, refreshInterval]);

  // While the session runs, every screen follows the broadcast of whoever controls it.
  const live = useMeetingBroadcast(meetingId, session?.meeting.status === "in_progress", { tick: voting.broadcastTick, connected: voting.connected });

  // Leaving full screen with the browser's own key also leaves presentation mode.
  useEffect(() => {
    function onFullscreenChange() {
      setFullscreen(Boolean(document.fullscreenElement));
      if (!document.fullscreenElement) setPresenting(false);
    }
    document.addEventListener("fullscreenchange", onFullscreenChange);
    return () => document.removeEventListener("fullscreenchange", onFullscreenChange);
  }, []);

  async function load(silent = false, afterMutation = false, queueIfBusy = false): Promise<void> {
    if (loadInFlight.current) {
      // A poll may predate the mutation: never mistake it for its fresh result.
      if (afterMutation) {
        await loadFinished.current;
        return load(silent, true);
      }
      // A room signal describes a confirmed change. Coalesce signals while an
      // older read is running, then read once more as soon as it finishes.
      if (queueIfBusy) queuedRoomRefresh.current = true;
      return;
    }
    loadInFlight.current = true;
    let finish!: () => void;
    loadFinished.current = new Promise<void>((resolve) => { finish = resolve; });
    if (!silent) setLoading(true);
    try {
      if (!silent) setLoadError(null);
      const snapshot = await roomRpc<RoomSnapshot>("get_meeting_room_snapshot_v2", { p_meeting_id: meetingId });
      const live = snapshot.session;
      const detail = snapshot.detail;
      const votes = snapshot.my_votes;
      const meetingDecisions = snapshot.decisions;
      const meetingRounds = snapshot.rounds;
      const attachments = snapshot.attachments;
      const pendingRejections = snapshot.pending_rejections;
      const failed = new Set(snapshot.failed_sections ?? []);
      if (["waiting_for_minutes", "waiting_for_approval", "closed", "archived"].includes(live.meeting.status)) {
        router.replace(`/admin/meetings/${meetingId}/minutes`);
        return;
      }
      if (!session) {
        // Open where the viewer has work: the roster until it is locked, one's own
        // check-in until it is confirmed, otherwise the meeting itself.
        const checkedIn = live.my_attendance?.verification_status === "verified";
        setTab(live.viewer.can_operate_attendance && !live.meeting.attendance_locked ? "attendance"
          : live.viewer.is_roster_member && !checkedIn && !live.meeting.attendance_locked ? "my-attendance" : "agenda");
      }
      setSession(live);
      setAgenda(detail.agenda_items ?? []);
      setStartedAt(sessionStartedAt(detail));
      setMyVotes(votes ?? []);
      setDecisions(meetingDecisions ?? []);
      setRounds(meetingRounds ?? []);
      setTopicAttachments(attachments ?? []);
      setRejectedVoteResolutions(Array.isArray(pendingRejections?.items) ? pendingRejections.items : []);
      // Optional sections arrive with the snapshot; a failed one is re-read alone so its real error shows.
      if (failed.has("timers") || !snapshot.timers) {
        await roomRpc<MeetingItemTimers>("list_meeting_item_timers_v2", { p_meeting_id: meetingId })
          .then((data) => setItemTimers({ data, clockOffsetMs: Date.parse(data.server_now) - Date.now() }))
          .catch(() => setItemTimers((current) => current));
      } else {
        const data = snapshot.timers;
        setItemTimers({ data, clockOffsetMs: Date.parse(data.server_now) - Date.now() });
      }
      if (failed.has("referrals") || !snapshot.referrals) {
        await roomRpc<MeetingReferrals>("list_meeting_referrals_v2", { p_meeting_id: meetingId })
          .then(setReferrals)
          .catch(() => setReferrals((current) => current));
      } else setReferrals(snapshot.referrals);
      // The structure only decorates the agenda: without it the opening card is not shown.
      if (snapshot.structure) setAgendaStructure(snapshot.structure);
      if (failed.has("assignments") || !snapshot.assignments) await refreshAssignments();
      else { setAssignments(snapshot.assignments); setAssignmentsError(null); }
      const rosterKey = `${meetingId}|${live.attendance.map((record) => `${record.user_id}:${record.status}:${record.verification_status ?? ""}`).join(",")}`;
      if (profilesLoadedFor.current !== rosterKey) {
        profilesLoadedFor.current = rosterKey;
        try {
          setProfiles(await roomRpc<MemberProfiles>("list_meeting_member_profiles_v2", { p_meeting_id: meetingId }));
          setProfilesError(null);
        } catch (error) {
          // The table still works without the cards; the failure is shown in the card the viewer opens.
          profilesLoadedFor.current = null;
          setProfilesError(messageOf(error, "تعذر تحميل بطاقات الأعضاء. أعد المحاولة بعد قليل."));
        }
      }
      if (historyLoadedForMeeting.current !== meetingId) {
        const topicIds = [...new Set((detail.agenda_items ?? []).map((item) => item.topic?.id).filter((id): id is string => Boolean(id)))];
        const entries = await Promise.all(topicIds.map(async (topicId) => {
          const [history, priorRoute] = await Promise.all([
            topicsRpc<TopicMeetingHistory[]>("get_topic_meeting_history", { p_topic_id: topicId }).catch(() => []),
            topicsRpc<PriorRouteRequest | null>("get_topic_prior_route_request", { p_topic_id: topicId }).catch(() => null),
          ]);
          return [topicId, { meetings: history.filter((entry) => entry.meeting.id !== meetingId), priorRoute }] as const;
        }));
        setTopicHistory(Object.fromEntries(entries));
        historyLoadedForMeeting.current = meetingId;
      }
    } catch (error) {
      const text = messageOf(error, "تعذر تحميل غرفة الاجتماع.");
      if (!silent) setLoadError(text);
      else setNotice({ kind: "error", text });
    } finally {
      loadInFlight.current = false;
      finish();
      if (!silent) setLoading(false);
      if (queuedRoomRefresh.current) {
        queuedRoomRefresh.current = false;
        void load(true);
      }
    }
  }

  async function refreshAssignments() {
    try {
      setAssignments(await roomRpc<MeetingAssignments>("list_meeting_assignments_v2", { p_meeting_id: meetingId }));
      setAssignmentsError(null);
    } catch (error) {
      setAssignmentsError(messageOf(error, "تعذر تحميل التكليفات. أعد المحاولة لعرضها وإضافتها."));
    }
  }

  async function castVote(roundId: string, value: VoteValue, note: string | null) {
    setNotice(null);
    try {
      const result = await roomRpc<{ accepted: boolean }>("cast_vote", { p_voting_round_id: roundId, p_vote_value: value, p_vote_note: note }, { signal: AbortSignal.timeout(20_000) });
      if (result.accepted !== true) throw new Error("Vote acknowledgement missing");
      voting.acknowledge(roundId);
      setMyVotes(current => current.map(vote => vote.voting_round_id === roundId ? { ...vote, has_voted: true } : vote));
      setNotice({ kind: "success", text: "تم تسجيل صوتك وملاحظتك بسرية." });
      return true;
    } catch (error) {
      setNotice({ kind: "error", text: messageOf(error, "لم يتأكد تسجيل صوتك. تحقّق من حالة التصويت قبل إعادة المحاولة.") });
      return false;
    }
  }

  async function runOpening(contract: "open_meeting_opening_item_v2" | "confirm_meeting_opening_item_v2", params: Record<string, unknown>, failure: string) {
    if (openingActivity.pendingKey) return;
    setOpeningActivity({ pendingKey: String(params.p_item_key), error: null });
    try {
      const updated = await roomRpc<AgendaStructure>(contract, { p_meeting_id: meetingId, ...params });
      if (Array.isArray(updated?.opening_items)) setAgendaStructure(updated);
      setOpeningActivity({ pendingKey: null, error: null });
    } catch (error) {
      setOpeningActivity({ pendingKey: null, error: error instanceof Error && /[؀-ۿ]/.test(error.message) ? error.message : failure });
    }
  }
  async function addLiveTopic(input: LiveTopicInput) {
    setTopicDialog({ pending: true, error: null });
    try {
      if (input.kind === "governed") await roomRpc("add_live_governed_topic_v2", { p_meeting_id: meetingId, p_topic_id: input.topicId });
      else await roomRpc("add_live_agenda_topic_v2", { p_meeting_id: meetingId, p_title_ar: input.title, p_description: input.description || null, p_requires_voting: input.requiresVoting, p_client_request_id: input.requestId });
      setTopicDialog(null);
      setTopicsVersion((n) => n + 1);
      setNotice({ kind: "success", text: "أُضيف الموضوع إلى «ما يستجد من أعمال»." });
      await load(true, true);
    } catch (error) {
      setTopicDialog({ pending: false, error: messageOf(error, "تعذرت إضافة الموضوع. أعد المحاولة.") });
    }
  }
  const searchLiveTopics = useCallback(async (query: string) =>
    (await roomRpc<{ items: EligibleTopic[] }>("search_live_governed_topics_v2", { p_meeting_id: meetingId, p_query: query || null, p_limit: 25, p_offset: 0 })).items ?? [],
  // roomRpc is stable for the meeting; the search only changes with it.
  // eslint-disable-next-line react-hooks/exhaustive-deps
  [meetingId]);
  const openOpeningItem = (key: string) => void runOpening("open_meeting_opening_item_v2", { p_item_key: key }, "تعذر فتح مناقشة البند. أعد المحاولة.");
  const confirmOpeningItem = (key: string, text: string) => void runOpening("confirm_meeting_opening_item_v2", { p_item_key: key, p_resolution_text: text }, "تعذر تسجيل الإقرار. أعد المحاولة.");
  async function perform(action: () => Promise<unknown>, success: string) {
    setBusy(true);
    setNotice(null);
    let done = false;
    try {
      await action();
      done = true;
      setNotice({ kind: "success", text: success });
      await load(true, true);
      return true;
    } catch (error) {
      // The action may have reached the server even when the answer or the refresh did not
      // come back, so the screen is always re-read, and the notice says which part failed.
      if (done) { setNotice({ kind: "error", text: `${success} لكن تعذر تحديث الشاشة؛ حدّث الصفحة للتأكد من الحالة.` }); return true; }
      const message = messageOf(error, "تعذر تنفيذ العملية.");
      const alreadyDone = /مفتوحة في هذا الاجتماع|مفتوح على هذا البند/.test(message);
      setNotice({ kind: alreadyDone ? "success" : "error", text: alreadyDone ? "التصويت مفتوح فعلاً؛ حُدّثت الشاشة لإظهاره." : message });
      void load(true, true).catch(() => undefined);
      return false;
    }
    finally { setBusy(false); }
  }

  async function createCheckInSession() {
    setBusy(true);
    setNotice(null);
    try {
      const result = await roomRpc<CheckInToken>("create_checkin_session", { p_meeting_id: meetingId, p_valid_for_minutes: 15 });
      setCheckIn(result);
      await load(true, true);
    } catch (error) { setNotice({ kind: "error", text: messageOf(error, "تعذر إنشاء رمز الحضور.") }); }
    finally { setBusy(false); }
  }

  function submitAttendance(record: Attendance, status: "present" | "absent" | "excused", note: string | null) {
    return perform(() => roomRpc("verify_attendance", { p_attendance_record_id: record.id, p_status: status, p_note: note, p_expected_updated_at: record.updated_at }), status === "present" ? "تم اعتماد حضور العضو وتحديث النصاب." : status === "excused" ? "تم تسجيل اعتذار العضو." : "تم تسجيل غياب العضو.");
  }

  function verifyAttendance(record: Attendance, status: "present" | "absent" | "excused") {
    const claimedByQr = record.verification_status === "pending_verification";
    // Marking a member present without their own check-in must carry a documented reason.
    if (!claimedByQr && status === "present") {
      setNotice(null);
      setReasonRequest({ kind: "manual-attendance", record });
      return;
    }
    void submitAttendance(record, status, null);
  }

  async function updateDiscussion(item: AgendaDiscussionItem, status: DiscussionStatus, notes: string | null) {
    // Saving the rapporteur's summary owns its feedback inside the summary card.
    // Do not duplicate the same failure at the top of the room.
    if (status === item.agenda_status) {
      setBusy(true);
      setNotice(null);
      try {
        await roomRpc("update_agenda_discussion", { p_agenda_item_id: item.id, p_status: status, p_discussion_notes: notes, p_expected_updated_at: item.updated_at });
        await load(true, true);
        return true;
      } catch {
        return false;
      } finally {
        setBusy(false);
      }
    }
    return perform(() => roomRpc("update_agenda_discussion", { p_agenda_item_id: item.id, p_status: status, p_discussion_notes: notes, p_expected_updated_at: item.updated_at }), status === "under_discussion" ? "بدأت مناقشة البند." : status === "discussed" ? "تم حفظ الملخص النهائي للبند بنجاح." : "أُجل البند مع توثيق السبب.");
  }

  function submitUnanimous(outcome: UnanimousOutcome, reason: string) {
    if (!unanimousItem || !session) return Promise.resolve(false);
    // The meeting's own token: if anything changed in the room meanwhile, the server refuses instead of recording a stale consensus.
    return perform(
      () => roomRpc("declare_unanimous_decision_v2", { p_agenda_item_id: unanimousItem.id, p_outcome: outcome, p_reason: reason, p_expected_meeting_updated_at: session.meeting.updated_at }),
      outcome === "approved"
        ? "سُجّلت الموافقة بالإجماع باسمك رئيساً للمجلس، وتحرك مسار الموضوع. صُغ نص القرار الآن."
        : "سُجّل الرفض بالإجماع باسمك رئيساً للمجلس. تابع نتيجة الرفض وفق مسار الموضوع.",
    );
  }

  function submitEarlyClose(reason: string, assignments: ChairVoteAssignment[]) {
    if (!earlyClose) return Promise.resolve(false);
    return perform(
      () => roomRpc("close_voting_round_by_chair_v2", { p_voting_round_id: earlyClose.round.id, p_reason: reason, p_assignments: assignments }),
      "أُغلق التصويت بقرارك وحُسبت النتيجة، وسُجّل الإغلاق في سجل المجلس.",
    );
  }

  function submitReason(reason: string) {
    if (!reasonRequest) return Promise.resolve(false);
    // The current copy of the item, so the concurrency check uses its latest timestamp.
    if (reasonRequest.kind === "postpone") return updateDiscussion(agenda.find((item) => item.id === reasonRequest.item.id) ?? reasonRequest.item, "postponed", reason);
    return submitAttendance(session?.attendance.find((record) => record.id === reasonRequest.record.id) ?? reasonRequest.record, "present", reason);
  }

  function submitDecision(text: string) {
    if (!decisionDraft) return Promise.resolve(false);
    const { round, decision } = decisionDraft;
    if (decision) {
      // The token of the text the editor started from, not of a newer polled copy:
      // if someone else saved meanwhile, the server refuses instead of overwriting them.
      return perform(() => roomRpc("update_meeting_decision_text", { p_decision_id: decision.id, p_decision_text: text, p_expected_updated_at: decision.updated_at }), "تم حفظ التعديل على نص القرار.");
    }
    if (round?.result === "approved") return perform(() => roomRpc("create_decision_from_voting_round", { p_voting_round_id: round.id, p_decision_text: text, p_requires_approval: true }), "تم حفظ صياغة القرار وإحالته للاعتماد.");
    // A rejected vote or a discussion-only item: the server decides the kind of decision from the item's state.
    return perform(() => roomRpc("record_agenda_item_decision_v2", { p_agenda_item_id: decisionDraft.item.id, p_decision_text: text }), "تم حفظ القرار وإحالته للاعتماد؛ يمكنك الآن إضافة التكليفات.");
  }

  async function resolveRejectedVote(resolution: "final_reject" | "return_to_origin", reason: string) {
    const item = rejectedVoteResolutions[0];
    if (!item) return;
    setBusy(true);
    setResolutionError(null);
    setNotice(null);
    try {
      await roomRpc("resolve_rejected_vote", {
        p_voting_round_id: item.voting_round_id,
        p_resolution: resolution,
        p_reason: reason || null,
        p_idempotency_key: crypto.randomUUID(),
        p_expected_version: item.expected_version,
      });
      setNotice({
        kind: "success",
        text: resolution === "return_to_origin"
          ? (item.has_lower_councils === false
            ? "أُعيد الموضوع لمقدّمه ليقدّمه من جديد."
            : `أُعيد الموضوع للمجالس الأدنى حتى ${item.origin_unit_name_ar ?? "المجلس الأول"}، وأُرسلت ملحوظة الإعادة لمحاضرها.`)
          : "تم توثيق الرفض النهائي وإغلاق مسار الموضوع.",
      });
      await load(true, true);
    } catch (error) {
      setResolutionError(messageOf(error, "تعذر توثيق قرار الرئيس. تحقّق من حالة التصويت ثم أعد المحاولة."));
    } finally {
      setBusy(false);
    }
  }

  async function confirmCompleteSession() {
    if (!session) return;
    const completed = await perform(() => roomRpc("complete_meeting_session", { p_meeting_id: meetingId, p_expected_updated_at: session.meeting.updated_at }), "انتهت الجلسة وانتقل الاجتماع إلى إعداد المحضر.");
    if (!completed) return;
    setCompleteConfirmation(false);
    router.push(`/admin/meetings/${meetingId}/minutes`);
  }

  function togglePresentation() {
    const next = !presenting;
    setPresenting(next);
    // Full screen is a convenience; presentation mode works when the browser refuses it.
    if (next) void roomRef.current?.requestFullscreen?.()?.catch(() => undefined);
    else if (document.fullscreenElement) void document.exitFullscreen?.()?.catch(() => undefined);
  }

  async function runAssignment(key: string, action: () => Promise<unknown>, fallback: string) {
    setAssignmentActivity({ key, errorKey: null, error: null });
    try {
      await action();
      await load(true, true);
      setAssignmentActivity({ key: null, errorKey: null, error: null });
      return true;
    } catch (error) {
      setAssignmentActivity({ key: null, errorKey: key, error: messageOf(error, fallback) });
      await load(true, true);
      return false;
    }
  }

  const assignmentActions = {
    onSearchUsers: async (query: string) => {
      const result = await roomRpc<{ users: AssignmentUserOption[] }>("search_meeting_assignment_options_v2", { p_meeting_id: meetingId, p_query: query, p_limit: 20 });
      return result.users;
    },
    onPreview: (agendaItemId: string, targets: AssignmentTargetSelection[]) => roomRpc<AssignmentPreview>("preview_meeting_assignment_targets_v2", {
      p_agenda_item_id: agendaItemId, p_selections: targets.map((target) => ({ kind: target.kind, id: target.id, scope_unit_id: target.scopeUnitId ?? null })),
    }),
    onCreate: (agendaItemId: string, input: NewAssignment) => runAssignment(NEW_ASSIGNMENT_KEY, async () => {
      const selections = input.targets.map((target) => ({ kind: target.kind, id: target.id, scope_unit_id: target.scopeUnitId ?? null }));
      const preview = await roomRpc<{ blockers: Array<{ unit_name_ar?: string | null; reason: string }> }>("preview_meeting_assignment_targets_v2", { p_agenda_item_id: agendaItemId, p_selections: selections });
      if (preview.blockers.length > 0) {
        throw new Error(preview.blockers.map((blocker) => `${blocker.unit_name_ar ?? "جهة مختارة"}: ${blocker.reason}`).join(" · "));
      }
      await roomRpc("propose_meeting_assignment_batch_v2", {
        p_agenda_item_id: agendaItemId, p_title: input.title, p_description: null,
        p_selections: selections, p_due_date: input.dueDate, p_follow_up_user_id: input.followUpId,
        p_requires_evidence: input.requiresEvidence, p_client_request_id: input.clientRequestId,
      });
    }, "تعذر حفظ التكليف."),
    onConfirm: (assignment: MeetingAssignment) => void runAssignment(assignment.id, () => assignment.assignment_batch_id
      ? roomRpc("confirm_meeting_assignment_batch_v2", { p_batch_id: assignment.assignment_batch_id, p_expected_revision: assignment.revision })
      : roomRpc("confirm_meeting_assignment_v2", { p_assignment_id: assignment.id, p_expected_revision: assignment.revision }), "تعذر اعتماد التكليف."),
    onWithdraw: (assignment: MeetingAssignment) => void runAssignment(assignment.id, () => assignment.assignment_batch_id
      ? roomRpc("withdraw_meeting_assignment_batch_v2", { p_batch_id: assignment.assignment_batch_id, p_expected_revision: assignment.revision })
      : roomRpc("withdraw_meeting_assignment_v2", { p_assignment_id: assignment.id, p_expected_revision: assignment.revision }), "تعذر سحب التكليف."),
  };

  function submitReferral(toUnitId: string, reason: string) {
    if (!referralItem) return Promise.resolve(false);
    // The item as the room last read it: a change from another screen is refused, not overwritten.
    const item = agenda.find((row) => row.id === referralItem.id) ?? referralItem;
    return perform(
      () => roomRpc("refer_agenda_item_v2", { p_agenda_item_id: item.id, p_to_unit_id: toUnitId, p_reason: reason, p_expected_updated_at: item.updated_at }),
      "أُحيل البند، وينتظر قبول الجهة المحال إليها.",
    );
  }

  async function setPlannedMinutes(agendaItemId: string, minutes: number | null, revision: number) {
    setPlannedState({ pendingItemId: agendaItemId, errorItemId: null, error: null });
    try {
      await roomRpc("set_agenda_item_planned_minutes_v2", { p_agenda_item_id: agendaItemId, p_minutes: minutes, p_expected_revision: revision });
      await load(true, true);
      setPlannedState({ pendingItemId: null, errorItemId: null, error: null });
    } catch (error) {
      setPlannedState({ pendingItemId: null, errorItemId: agendaItemId, error: messageOf(error, "تعذر حفظ مدة البند.") });
      await load(true, true);
    }
  }

  async function setItemDownloads(agendaItemId: string, allowed: boolean, revision: number) {
    setDownloadState({ pendingItemId: agendaItemId, errorItemId: null, error: null });
    try {
      await roomRpc("set_agenda_item_downloads_v2", { p_agenda_item_id: agendaItemId, p_allowed: allowed, p_expected_revision: revision });
      await load(true, true);
      setDownloadState({ pendingItemId: null, errorItemId: null, error: null });
    } catch (error) {
      setDownloadState({ pendingItemId: null, errorItemId: agendaItemId, error: messageOf(error, "تعذر حفظ إذن التنزيل.") });
      await load(true, true);
    }
  }

  function toggleFullscreen() {
    // A member may fill the screen with the meeting; the browser may refuse, and the room still works.
    if (document.fullscreenElement) void document.exitFullscreen?.()?.catch(() => undefined);
    else void roomRef.current?.requestFullscreen?.()?.catch(() => undefined);
  }

  if (loading && !session) return <div className="grid min-h-96 place-items-center font-sans"><p role="status" className="m-0 text-q-ui font-bold text-q-text-2">جارٍ تجهيز غرفة الاجتماع…</p></div>;
  if (!session) return <div className="flex flex-col items-start gap-3 font-sans"><InlineMessage tone="error">{loadError ?? "تعذر تحميل بيانات الجلسة. أعد المحاولة من صفحة الاجتماعات."}</InlineMessage><Button variant="secondary" onClick={() => void load()}>إعادة المحاولة</Button></div>;

  const operator = session.viewer.can_operate_attendance;
  const rapporteur = session.viewer.mode === "rapporteur";
  const pendingVotes = myVotes.filter((vote) => !vote.has_voted);
  const hasActiveVoting = rounds.some((round) => round.status === "open") || pendingVotes.length > 0 || session.open_voting_rounds.length > 0;
  const activeVotingError = hasActiveVoting ? voting.error : null;
  const dialogError = notice?.kind === "error" ? notice.text : null;
  // Once the roster is locked a member has nothing else to open: their screen follows the broadcast.
  const followsBroadcast = Boolean(live.broadcast?.active && !live.broadcast.viewer_controls)
    && session.viewer.mode === "member" && !session.viewer.can_manage_voting && session.meeting.attendance_locked;
  const activeTab: RoomTab = presenting || followsBroadcast ? "agenda" : tab;
  const tabs: Array<{ value: RoomTab; label: string; count?: number }> = followsBroadcast ? [] : [
    ...(session.viewer.is_roster_member ? [{ value: "my-attendance" as const, label: "حضوري الشخصي" }] : []),
    ...(operator ? [{ value: "attendance" as const, label: "إدارة الحضور" }] : []),
    { value: "agenda", label: "جدول الأعمال والتصويت", count: pendingVotes.length },
  ];

  const ballots = pendingVotes.slice(0, 1).map((vote) => <MemberVoteCard key={vote.voting_round_id} vote={vote} busy={busy || Boolean(activeVotingError)} unavailableReason={activeVotingError} onCast={castVote} />);
  const steering = session.viewer.mode !== "member" || session.viewer.can_manage_voting;
  const inOpening = isOpeningPhase(agendaStructure, agenda, rounds.length > 0 || decisions.length > 0);
  const stageProps = { session, agenda, rounds, decisions, referrals: referrals?.referrals, profiles, profilesError };

  const sectionNav = !presenting && tabs.length > 1 ? (
    <nav aria-label="أقسام غرفة الاجتماع" className="flex w-full gap-1 overflow-x-auto rounded-q-control bg-q-surface-2 p-1 sm:w-auto">
      {tabs.map((entry) => (
        <button
          key={entry.value}
          type="button"
          onClick={() => setTab(entry.value)}
          aria-current={activeTab === entry.value ? "page" : undefined}
          className={cn(
            "flex min-h-11 flex-1 items-center justify-center gap-2 whitespace-nowrap rounded-q-control px-3 text-q-ui font-bold transition-colors sm:flex-none",
            activeTab === entry.value ? "bg-q-primary text-q-on-primary" : "bg-transparent text-q-text hover:bg-q-surface",
          )}
        >
          {entry.label}
          {entry.count ? <Badge tone="danger">{entry.count}</Badge> : null}
        </button>
      ))}
    </nav>
  ) : null;

  return (
    <div
      ref={roomRef}
      data-theme={theme.dark ? "dark" : undefined}
      className={cn(
        "flex flex-col gap-3 bg-q-bg font-sans text-q-text",
        (theme.dark || presenting) && "rounded-q-card bg-q-bg p-3 sm:p-4",
        // One fixed screen for whoever steers the meeting; the columns scroll inside it.
        steering && activeTab === "agenda" && "lg:h-[calc(100dvh-9.5rem)]",
        (presenting || fullscreen) && "h-dvh overflow-hidden p-3 sm:p-4 lg:h-dvh",
      )}
    >
      {notice && <InlineMessage tone={notice.kind === "success" ? "success" : "error"} className="shrink-0 border border-q-border text-q-ui">{notice.text}</InlineMessage>}
      {activeVotingError && <InlineMessage tone="error">{activeVotingError}<Button variant="secondary" onClick={voting.reconnect}>إعادة الاتصال بالتصويت</Button></InlineMessage>}

      <RoomTopBar
        session={session}
        startedAt={startedAt}
        dark={theme.dark}
        onToggleTheme={theme.toggle}
        presentation={session.viewer.can_manage_session ? { active: presenting, onToggle: togglePresentation } : undefined}
        fullscreen={session.viewer.can_manage_session ? undefined : { active: fullscreen, onToggle: toggleFullscreen }}
        sections={sectionNav}
        continuationReason={session.meeting.quorum_continuation?.reason ?? null}
      />

      {!presenting && activeTab !== "agenda" && ballots}

      <QuorumDecisionGate session={session} busy={busy} showContinuation={false} onChoose={async (action, reason) => {
        const saved = await perform(() => roomRpc("apply_quorum_failure", { p_meeting_id: meetingId, p_action: action, p_reason: reason, p_expected_updated_at: session.meeting.updated_at }), action === "postpone" ? "أُجل الاجتماع لعدم اكتمال النصاب." : "سُجل قرار المتابعة بنصاب غير مكتمل وسيظهر في القرارات والمحضر.");
        if (saved && action === "postpone") router.push("/admin/meetings");
        return saved;
      }} />

      {activeTab === "my-attendance" ? (
        <MemberCheckInCard meetingId={meetingId} attendance={session.my_attendance} canCheckIn={session.viewer.can_self_check_in} onCompleted={async (text) => { setNotice({ kind: "success", text }); await load(true, true); }} />
      ) : activeTab === "attendance" && operator ? (
        <ChairAttendanceConsole
          session={session}
          busy={busy}
          canLock={session.viewer.can_lock_attendance}
          onOpenQr={() => void createCheckInSession()}
          onRefreshQuorum={() => void perform(() => roomRpc("recalculate_meeting_quorum", { p_meeting_id: meetingId, p_record_snapshot: true }), "تم تحديث النصاب.")}
          onVerify={verifyAttendance}
          onLock={() => void perform(() => roomRpc("lock_attendance_roster", { p_meeting_id: meetingId, p_expected_updated_at: session.meeting.updated_at }), "تم تثبيت سجل الحضور واعتماد النصاب.")}
        />
      ) : (
        <div className={cn("min-h-0 flex-1", (presenting || fullscreen) && "overflow-y-auto")}>{inOpening && agendaStructure ? <OpeningStage meetingId={meetingId} items={agendaStructure.opening_items} canRun={agendaStructure.can_complete_opening} activity={openingActivity} onOpen={openOpeningItem} onConfirm={confirmOpeningItem} onAddTopic={agendaStructure.can_complete_opening ? () => setTopicDialog({ pending: false, error: null }) : undefined} topicsVersion={topicsVersion} aside={<RoomStage {...stageProps} compact />} /> : <AgendaWorkspace
          structure={agendaStructure}
          stage={(focusItemId) => <RoomStage {...stageProps} focusItemId={focusItemId} />}
          compactStage={(focusItemId) => <RoomStage {...stageProps} compact focusItemId={focusItemId} />}
          ballot={ballots.length ? <div className="flex flex-col gap-3">{ballots}</div> : undefined}
          session={session}
          agenda={agenda}
          attachments={topicAttachments}
          topicHistory={topicHistory}
          rounds={rounds}
          decisions={decisions}
          busy={busy}
          presenting={presenting}
          broadcast={live.broadcast}
          broadcastPending={live.pending}
          broadcastError={live.error}
          onBroadcast={live.choose}
          onHandOver={(toRole) => void live.handOver(toRole)}
          onBroadcastDocument={live.openDocument}
          timers={itemTimers}
          plannedMinutes={{ ...plannedState, onChange: (itemId, minutes, revision) => void setPlannedMinutes(itemId, minutes, revision) }}
          downloads={{ ...downloadState, onChange: (itemId, allowed, revision) => void setItemDownloads(itemId, allowed, revision) }}
          onUpdateDiscussion={updateDiscussion}
          onRequestPostpone={(item) => { setNotice(null); setReasonRequest({ kind: "postpone", item }); }}
          referrals={referrals}
          assignments={{ data: assignments, error: assignmentsError, onRetry: () => void refreshAssignments(), activity: assignmentActivity, ...assignmentActions }}
          onRequestReferral={(item) => { setNotice(null); setReferralItem(item); }}
          onOpenRound={(item) => void perform(() => roomRpc("open_voting_round", { p_agenda_item_id: item.id, p_expected_meeting_updated_at: session.meeting.updated_at }), "فُتحت جولة التصويت لهذا البند.")}
          onRequestUnanimous={(item) => { setNotice(null); setUnanimousItem(item); }}
          onRequestEarlyClose={(item, round) => { setNotice(null); setEarlyClose({ item, round }); }}
          onAddTopic={agendaStructure?.can_complete_opening ? () => setTopicDialog({ pending: false, error: null }) : undefined}
          onCloseRound={(round) => void perform(() => roomRpc("close_voting_round", { p_voting_round_id: round.id, p_reason: "إغلاق الجولة بعد اكتمال التصويت." }), "أُغلقت الجولة وحُسبت النتيجة.")}
          onCreateDecision={(round, item) => { setNotice(null); setDecisionDraft({ round, item }); }}
          onEditDecision={(decision, item, round) => { setNotice(null); setDecisionDraft({ round, item, decision }); }}
          onComplete={() => { setNotice(null); setCompleteConfirmation(true); }}
        />}</div>
      )}

      {checkIn && <AttendanceQrDialog meetingId={meetingId} token={checkIn.token} expiresAt={checkIn.expires_at} publicOrigin={publicCheckInOrigin} attendance={session.attendance} viewerUserId={session.viewer.user_id} busy={busy} onVerify={verifyAttendance} onClose={() => setCheckIn(null)} onRenew={() => void createCheckInSession()} />}

      {decisionDraft && <DecisionComposerDialog key={decisionDraft.decision?.id ?? decisionDraft.item.id} item={decisionDraft.item} round={decisionDraft.round} decision={decisionDraft.decision} busy={busy} error={dialogError} isRapporteur={rapporteur} onClose={() => setDecisionDraft(null)} onSubmit={submitDecision} />}

      {rejectedVoteResolutions[0] && (
        <RejectedVoteResolutionDialog
          item={rejectedVoteResolutions[0]}
          pending={busy}
          error={resolutionError}
          onSubmit={(resolution, reason) => void resolveRejectedVote(resolution, reason)}
        />
      )}

      {topicDialog && <LiveTopicDialog beforeApproval={Boolean(agendaStructure?.opening_items.some((item) => item.key === "agenda_approval" && item.status !== "done"))} pending={topicDialog.pending} error={topicDialog.error} onClose={() => setTopicDialog(null)} onSubmit={(input) => void addLiveTopic(input)} onSearch={searchLiveTopics} />}
      {earlyClose && (
        <ChairCloseVoteDialog
          topicTitle={earlyClose.item.topic?.title_ar ?? "البند"}
          votedCount={(earlyClose.round.participation ?? []).filter((person) => person.has_voted).length}
          waiting={(earlyClose.round.participation ?? []).filter((person) => !person.has_voted)}
          busy={busy}
          error={dialogError}
          onClose={() => setEarlyClose(null)}
          onSubmit={submitEarlyClose}
        />
      )}
      {unanimousItem && (
        <UnanimousDecisionDialog
          topicTitle={unanimousItem.topic?.title_ar ?? "البند"}
          presentCount={session.attendance.filter((record) => ["present", "late"].includes(record.status) && record.verification_status === "verified").length}
          busy={busy}
          error={dialogError}
          onClose={() => setUnanimousItem(null)}
          onSubmit={submitUnanimous}
        />
      )}
      {referralItem && (
        <ReferralDialog
          topicTitle={referralItem.topic?.title_ar ?? "البند"}
          destinations={referrals?.destinations ?? []}
          busy={busy}
          error={dialogError}
          onClose={() => setReferralItem(null)}
          onSubmit={submitReferral}
        />
      )}
      {reasonRequest?.kind === "postpone" && (
        <ReasonDialog
          title="تأجيل البند"
          description={`يُؤجَّل «${reasonRequest.item.topic?.title_ar ?? "البند"}» ويُسجَّل السبب في المحضر.`}
          label="سبب تأجيل البند"
          initialValue={reasonRequest.item.discussion_notes ?? ""}
          confirmLabel="تأجيل البند وتوثيق السبب"
          busy={busy}
          error={dialogError}
          onClose={() => setReasonRequest(null)}
          onSubmit={submitReason}
        />
      )}
      {reasonRequest?.kind === "manual-attendance" && (
        <ReasonDialog
          title="اعتماد الحضور يدوياً"
          description={`لم يسجّل ${reasonRequest.record.full_name_ar} حضوره برمز الحضور، فيلزم سبب موثق لاعتماده حاضراً.`}
          label="سبب اعتماد الحضور يدوياً"
          initialValue="تحقق مباشر داخل القاعة"
          confirmLabel="اعتماد العضو حاضراً"
          busy={busy}
          error={dialogError}
          onClose={() => setReasonRequest(null)}
          onSubmit={submitReason}
        />
      )}

      {completeConfirmation && (
        <Dialog
          title="إنهاء الجلسة وإعداد المحضر"
          description="الانتقال من إدارة الجلسة إلى توثيق نسختها النهائية."
          onClose={() => setCompleteConfirmation(false)}
          closeDisabled={busy}
          footer={<>
            {dialogError && <InlineMessage tone="error" className="w-full">{dialogError}</InlineMessage>}
            <Button variant="ghost" onClick={() => setCompleteConfirmation(false)} disabled={busy}>عودة</Button>
            <Button onClick={() => void confirmCompleteSession()} pending={busy} pendingLabel="جارٍ إنهاء الجلسة…">إنهاء الجلسة والانتقال</Button>
          </>}
        >
          <p className="m-0 text-q-body">سيتم قفل المناقشات والتصويتات، وتغيير حالة الاجتماع إلى «بانتظار المحضر»، ثم فتح مساحة إعداد المحضر مباشرة.</p>
          <InlineMessage tone="info">يمكن للمقرر تجهيز المسودة ومراجعتها، ثم يرسل النسخة النهائية لجميع الحاضرين للتوقيع والمصادقة.</InlineMessage>
        </Dialog>
      )}
    </div>
  );
}

function messageOf(error: unknown, fallback: string) { return error instanceof Error && /[\u0600-\u06ff]/.test(error.message) ? error.message : fallback; }
