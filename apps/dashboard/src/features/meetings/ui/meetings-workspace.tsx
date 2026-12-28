"use client";
import { addAgendaItemsInOrder } from "../model/agenda-bulk-add";
import { useDeferredValue, useEffect, useEffectEvent, useRef, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  AlertCircle, Calendar, CalendarDays, Check, ChevronLeft, Clock, FileText, LoaderCircle, MapPin, Play, Plus, Search, Users, X, SlidersHorizontal,
} from "lucide-react";
import { meetingRpc as rpc } from "../api/meetings-client";
import {
  isAgendaEditable, meetingStatusLabels as statusLabels, meetingStatusTone as statusTone,
  type AgendaCandidate, type Meeting, type MeetingDetail, type MeetingFormOptions,
  type MeetingMinutes, type MeetingReadiness, type MeetingStartTiming, type MeetingTopicAttachment, type MinuteApproval, type MinuteReturnRequest, type ScheduledAgendaSuggestion, type SignatureStrokes,
  type MeetingKind,
} from "../model/meeting";
import { Button } from "@/shared/ui/button";
import { MeetingQuorumField } from "./meeting-quorum-field";
import { academicYearLabel, meetingLocationLabel, meetingScheduleLabel, meetingTimeLabel } from "../model/meeting-schedule";
import { localDateKey, meetingOperationalGroup } from "../model/meeting-operational-state";
import { MeetingAgendaPanel } from "./meeting-agenda-panel";
import { useAgendaStructure } from "./use-agenda-structure";
import { ScheduledAgendaSuggestions } from "./scheduled-agenda-suggestions";
import { ScheduledAgendaProposalDialog } from "./scheduled-agenda-proposal-dialog";
import {AgendaCandidateCard} from "./submitted-agenda-suggestions";
import {AgendaInstructionsDialog} from "./agenda-instructions-dialog";
import {AgendaCandidateDetailsDialog} from "./agenda-candidate-details-dialog";
import { CompletedMeetingSummary } from "./completed-meeting-summary";
import { MeetingMinutesWorkspace } from "./meeting-minutes-workspace";
import { InvitationTimingDialog } from "./invitation-timing-dialog";
import { MeetingStartConfirmationDialog } from "./meeting-start-confirmation-dialog";
import { MeetingPreparationConfirmationDialog } from "./meeting-preparation-confirmation-dialog";
import { DirectAgendaTopicDialog } from "./direct-agenda-topic-dialog";
import { InlineMessage } from "@/shared/ui/inline-message";
import { Dialog } from "@/shared/ui/dialog";
import { SegmentedControl } from "@/shared/ui/segmented-control";
import { MeetingScheduleDialog } from "./meeting-schedule-dialog";
import { MeetingArchivePolicy } from "./meeting-archive-policy";
import { Card } from "@/shared/ui/card";
import { Badge } from "@/shared/ui/badge";
import { cn } from "@/shared/lib/utils";
import { MeetingRow } from "./meeting-row";
import { calendarRange, MeetingsCalendar, type CalendarMode } from "./meetings-calendar";

type MeetingSearchResult = { items: Meeting[]; total: number; counts?: Record<string, number>; councils?: Array<{ id: string; name_ar: string }> };
type Notice = { kind: "success" | "error"; text: string };
type MeetingSeries = {
  id: string; title_ar: string; frequency: "weekly" | "monthly" | "quarterly" | "semiannual" | "annual" | "custom"; interval_count: number;
  occurrence_count: number; starts_on: string;
  occurrences: Array<{ meeting_id: string; occurrence_number: number; scheduled_date: string; meeting_no: string; status: string; title_ar: string }>;
};
const frequencyLabels: Record<MeetingSeries["frequency"], string> = {
  weekly: "أسبوعية", monthly: "شهرية", quarterly: "ربعية", semiannual: "نصف سنوية",
  annual: "سنوية", custom: "مخصصة",
};
function meetingErrorMessage(error: unknown, fallback: string) {
  const message = error instanceof Error ? error.message : fallback;
  if (message.includes("agenda is locked in meeting status")) {
    return "لا يمكن تعديل جدول الأعمال بعد بدء الاجتماع. اختر اجتماعًا في حالة مسودة أو مجدولًا.";
  }
  return message;
}

const meetingGroups = [
  { key: "upcoming", label: "القادمة", description: "مجدولة وجاهزة للبدء", statuses: ["ready_to_start", "scheduled"] },
  { key: "future", label: "المستقبلية", description: "دورات لم تبدأ فترة إعدادها؛ للاطلاع فقط", statuses: [] },
  { key: "missed", label: "تحتاج إجراء", description: "انتهت فترة دورتها ولم تنعقد؛ تُعقد بسبب حتى بداية الدورة التالية", statuses: [] },
  { key: "live", label: "منعقدة الآن", description: "جلسات قيد الانعقاد", statuses: ["in_progress"] },
  { key: "completion", label: "قيد الإكمال", description: "المحاضر والمصادقات", statuses: ["waiting_for_minutes", "waiting_for_approval"] },
  { key: "completed", label: "المكتملة", description: "اعتُمدت محاضرها", statuses: ["closed"] },
  { key: "archived", label: "الأرشيف", description: "أُرشفت تلقائيًا بعد اعتماد محاضرها", statuses: ["archived"] },
  { key: "drafts", label: "المسودات", description: "اجتماعات قيد التجهيز", statuses: ["draft"] },
  { key: "not_held", label: "لم تُنفذ", description: "دورات انتهت دون انعقاد", statuses: ["not_held"] },
  { key: "cancelled", label: "الملغاة", description: "اجتماعات أُلغي انعقادها", statuses: ["cancelled"] },
] as const;

const filterField = "h-11 rounded-q-control border border-q-border bg-q-surface px-3 text-q-ui font-normal text-q-text outline-none focus:border-q-primary focus:ring-2 focus:ring-q-primary/20";

function groupedMeetings(meetings: Meeting[], today: string) {
  return meetingGroups.map((group) => ({
    ...group,
    meetings: meetings.filter((meeting) => meetingOperationalGroup(meeting, today) === group.key),
  })).filter((group) => group.meetings.length > 0);
}

/** The archive shelved by council, then academic year (newest first), then session number. */
function archiveShelves(meetings: Meeting[]) {
  const shelves = new Map<string, { key: string; label: string; council: string; year: string; meetings: Meeting[] }>();
  for (const meeting of meetings) {
    const council = meeting.unit_name_ar ?? meeting.governance_unit_name_ar ?? "مجلس غير محدد";
    const year = academicYearLabel(meeting.academic_year_start) ?? "";
    const key = `${council}|${year}`;
    const shelf = shelves.get(key) ?? { key, council, year, label: year ? `${council} — العام الجامعي ${year}` : council, meetings: [] };
    shelf.meetings.push(meeting); shelves.set(key, shelf);
  }
  return [...shelves.values()]
    .sort((a, b) => a.council.localeCompare(b.council, "ar") || b.year.localeCompare(a.year))
    .map((shelf) => ({ ...shelf, meetings: shelf.meetings.sort((a, b) => (b.session_sequence_no ?? 0) - (a.session_sequence_no ?? 0)) }));
}

function agendaLockMessage(status: string) {
  if (status === "waiting_for_minutes") return "انتهت الجلسة، وأصبح جدول الأعمال ثابتًا لحين إعداد المحضر.";
  if (status === "waiting_for_approval") return "انتهت الجلسة، والمحضر الآن بانتظار المصادقات النهائية.";
  if (status === "closed" || status === "archived") return "اكتمل الاجتماع واعتمد محضره؛ جدول الأعمال محفوظ كسجل نهائي.";
  if (status === "cancelled") return "أُلغي الاجتماع وأصبح جدول أعماله للعرض فقط.";
  if (status === "not_held") return "انتهت دورة الاجتماع دون انعقاده؛ السجل محفوظ للقراءة فقط.";
  return "بدأ الاجتماع، لذلك أصبح جدول الأعمال مقفلًا ولا يمكن إضافة أو إزالة موضوعات.";
}

export function MeetingsWorkspace({ initialMeetingId, initialCouncilId }: { initialMeetingId?: string; initialCouncilId?: string }) {
  const router = useRouter();
  const focused = Boolean(initialMeetingId);
  const [confirmation, setConfirmation] = useState<{ message: string; input: boolean } | null>(null);
  const [confirmationValue, setConfirmationValue] = useState("");
  const confirmationResolve = useRef<((value: string | null) => void) | null>(null);
  function requestConfirmation(message: string, input = false) {
    setConfirmationValue("");
    setConfirmation({ message, input });
    return new Promise<string | null>((resolve) => { confirmationResolve.current = resolve; });
  }
  function finishConfirmation(value: string | null) {
    const resolve = confirmationResolve.current;
    confirmationResolve.current = null;
    setConfirmation(null);
    resolve?.(value);
  }
  useEffect(() => () => { confirmationResolve.current?.(null); }, []);
  const [meetings, setMeetings] = useState<Meeting[]>([]);
  const [series, setSeries] = useState<MeetingSeries[]>([]);
  const [total, setTotal] = useState(0);
  const [loading, setLoading] = useState(!initialMeetingId);
  const [refreshing, setRefreshing] = useState(false);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [notice, setNotice] = useState<Notice | null>(null);
  const [selected, setSelected] = useState<MeetingDetail | null>(null);
  const agendaStructure = useAgendaStructure(selected?.id, `${selected?.updated_at ?? ""}:${selected?.agenda_items?.length ?? 0}`);
  const [instructionTarget,setInstructionTarget]=useState<{topicId:string;title:string;text:string;updatedAt?:string}|null>(null);
  const [candidateTarget,setCandidateTarget]=useState<AgendaCandidate|null>(null);
  const [detailLoading, setDetailLoading] = useState(false);
  const [detailError, setDetailError] = useState<string | null>(null);
  const [createModal, setCreateModal] = useState(false);
  const [editModal, setEditModal] = useState(false);
  const [invitationModal, setInvitationModal] = useState(false);
  const [startTiming, setStartTiming] = useState<MeetingStartTiming | null>(null);
  const [preparationConfirmationOpen, setPreparationConfirmationOpen] = useState(false);
  const [startSessionPending, setStartSessionPending] = useState(false);
  const [startSessionError, setStartSessionError] = useState<string | null>(null);
  const [creating, setCreating] = useState(false);
  const [recurring, setRecurring] = useState(false);
  const [recurrenceFrequency, setRecurrenceFrequency] = useState<MeetingSeries["frequency"]>("monthly");
  const [selectedMeetingTypeId, setSelectedMeetingTypeId] = useState("");
  const [meetingKind, setMeetingKind] = useState<MeetingKind>("regular");
  const kindTypes = (kind: MeetingKind) => (meetingOptions?.meeting_types ?? []).filter((type) => (type.kind ?? "regular") === kind);
  const [meetingOptions, setMeetingOptions] = useState<MeetingFormOptions | null>(null);
  const [meetingOptionsLoading, setMeetingOptionsLoading] = useState(false);
  const [agendaCandidates, setAgendaCandidates] = useState<AgendaCandidate[]>([]);
  // Topics ticked in «الموضوعات المقترحة», in the order ticked: that order becomes their agenda order.
  const [agendaSelection, setAgendaSelection] = useState<string[]>([]);
  const [bulkProgress, setBulkProgress] = useState<{ done: number; total: number } | null>(null);
  const [bulkFailures, setBulkFailures] = useState<Array<{ topicId: string; label: string; message: string }>>([]);
  const [agendaSearchNotice,setAgendaSearchNotice]=useState<string|null>(null);
  const [eligibleAgendaCount, setEligibleAgendaCount] = useState<number | null>(null);
  const [agendaLoading, setAgendaLoading] = useState(false);
  const [agendaModal, setAgendaModal] = useState(false);
  const [scheduledProposal, setScheduledProposal] = useState<ScheduledAgendaSuggestion | null>(null);
  const [directTopicModal, setDirectTopicModal] = useState(false);
  const [directTopicPending, setDirectTopicPending] = useState(false);
  const [directTopicError, setDirectTopicError] = useState<string | null>(null);
  const [agendaQuery, setAgendaQuery] = useState("");
  const [query, setQuery] = useState("");
  const deferredQuery = useDeferredValue(query);
  const [fromDate, setFromDate] = useState("");
  const [toDate, setToDate] = useState("");
  const [activeGroup, setActiveGroup] = useState("all");
  const [viewMode, setViewMode] = useState<"list" | CalendarMode>("list");
  const [calendarCursor, setCalendarCursor] = useState(() => new Date());
  const [calendarItems, setCalendarItems] = useState<Meeting[]>([]);
  const [calendarLoading, setCalendarLoading] = useState(false);
  const [unitFilter, setUnitFilter] = useState(initialCouncilId ?? "");
  const [stageCounts, setStageCounts] = useState<Record<string, number>>({});
  const [councils, setCouncils] = useState<Array<{ id: string; name_ar: string }>>([]);
  const [loadingMore, setLoadingMore] = useState(false);
  const [filtersOpen, setFiltersOpen] = useState(false);
  const [minutes, setMinutes] = useState<MeetingMinutes | null>(null);
  const [minutesLoading, setMinutesLoading] = useState(false);
  const [minutesText, setMinutesText] = useState("");
  const [readiness, setReadiness] = useState<MeetingReadiness | null>(null);
  const [topicAttachments, setTopicAttachments] = useState<MeetingTopicAttachment[]>([]);
  const [downloadState, setDownloadState] = useState<{ pendingItemId: string | null; errorItemId: string | null; error: string | null }>({ pendingItemId: null, errorItemId: null, error: null });
  const listRequestRef = useRef<AbortController | null>(null);
  const lastListSuccessAtRef = useRef(0);
  const initialManagedMeetingRef = useRef<string | null>(null);
  const today = localDateKey();
  // Councils the server reports come first, so a council without meetings is still
  // selectable; meeting rows then add the council status for the "not activated" label.
  const councilOptions = Array.from([
    ...councils.map((council) => [council.id, { name: council.name_ar, status: undefined as string | null | undefined }] as const),
    ...[...meetings, ...calendarItems].filter((item) => item.governance_unit_id).map((item) => [item.governance_unit_id!, {
      name: item.unit_name_ar ?? item.governance_unit_name_ar ?? "مجلس",
      status: item.governance_unit_status,
    }] as const),
  ].reduce((map, [id, option]) => {
    const previous = map.get(id);
    map.set(id, { name: previous?.name ?? option.name, status: option.status ?? previous?.status });
    return map;
  }, new Map<string, { name: string; status: string | null | undefined }>()));
  const search = query.trim();
  const matchesSearch = (meeting: Meeting) => !search || [meeting.title_ar, meeting.meeting_no, meeting.unit_name_ar, meeting.governance_unit_name_ar].some((value) => value?.includes(search));
  // The list is searched, narrowed by council and by stage, and counted on the
  // server, so a tab shows every meeting of its stage, not those among the latest
  // fifty. The calendar is read per council on the server and narrowed by stage here.
  const operationalMeetings = meetings;
  const visibleCalendarItems = calendarItems.filter((meeting) => matchesSearch(meeting) && (activeGroup === "all" || meetingOperationalGroup(meeting, today) === activeGroup));
  const refinements = [unitFilter, activeGroup !== "all", viewMode === "list" && fromDate, viewMode === "list" && toDate].filter(Boolean).length;
  const filtersActive = Boolean(query || fromDate || toDate || unitFilter || activeGroup !== "all");

  const loadCalendar = useEffectEvent(async () => {
    if (viewMode === "list") return;
    const range = calendarRange(calendarCursor, viewMode);
    setCalendarLoading(true); setLoadError(null);
    try {
      const result = await rpc<Meeting[]>("list_meetings_calendar_v2", { p_from_date: range.from, p_to_date: range.to, p_unit_ids: unitFilter ? [unitFilter] : null }, { timeoutMs: 12_000 });
      setCalendarItems(result ?? []);
    } catch (error) { setLoadError(error instanceof Error ? error.message : "تعذر تحميل تقويم الاجتماعات."); }
    finally { setCalendarLoading(false); }
  });

  async function loadMeetings(options: { background?: boolean } = {}) {
    listRequestRef.current?.abort();
    const controller = new AbortController();
    listRequestRef.current = controller;
    if (options.background) setRefreshing(true);
    else setLoading(true);
    setLoadError(null);
    try {
      const seriesRequest = rpc<MeetingSeries[]>("list_meeting_series", {}, { signal: controller.signal, timeoutMs: 12_000 })
        .catch(() => []);
      const result = await rpc<MeetingSearchResult>("search_meetings_v2", {
        p_query: deferredQuery.trim() || null, p_stage: activeGroup === "all" ? null : activeGroup, p_unit_id: unitFilter || null,
        p_from_date: fromDate || null, p_to_date: toDate || null, p_limit: 50, p_offset: 0,
      }, { signal: controller.signal, timeoutMs: 12_000 });
      if (controller.signal.aborted) return;
      setMeetings(result.items ?? []);
      setTotal(result.total ?? 0);
      setStageCounts(result.counts ?? {});
      setCouncils(result.councils ?? []);
      lastListSuccessAtRef.current = Date.now();
      setLoading(false);
      const nextMeetings = result.items ?? [];
      if (!focused && (!nextMeetings.length || (selected && !nextMeetings.some((meeting) => meeting.id === selected.id)))) {
        setSelected(null);
      }
      const nextSeries = await seriesRequest;
      if (!controller.signal.aborted) setSeries(nextSeries);
    } catch (err) {
      if ((err as { name?: string }).name === "AbortError") return;
      controller.abort();
      const message = err instanceof Error ? err.message : "تعذر تحميل الاجتماعات.";
      const requestId = typeof err === "object" && err !== null && "requestId" in err && typeof err.requestId === "string"
        ? err.requestId
        : null;
      setLoadError(requestId ? `${message} مرجع المتابعة: ${requestId}` : message);
    } finally {
      if (listRequestRef.current === controller) {
        listRequestRef.current = null;
        setLoading(false);
        setRefreshing(false);
      }
    }
  }

  async function openDetail(meetingId: string, options: { background?: boolean } = {}) {
    const background = options.background === true && selected?.id === meetingId;
    if (!background) setDetailLoading(true);
    setDetailError(null);
    if (!background) setNotice(null);
    try {
      const detail = await rpc<MeetingDetail>("get_meeting_detail", { p_meeting_id: meetingId }, { timeoutMs: 12_000 });
      if (!detail?.id) throw new Error("لم يُرجع الخادم بيانات الاجتماع المطلوبة.");
      setSelected(detail);
      try { setTopicAttachments(await rpc<MeetingTopicAttachment[]>("list_meeting_topic_attachments", { p_meeting_id: meetingId }, { timeoutMs: 12_000 })); }
      catch { setTopicAttachments([]); }
      if (isAgendaEditable(detail.status) && detail.capabilities?.can_manage_agenda) {
        try {
          const candidates = await rpc<{ total?: number }>("search_eligible_agenda_topics", {
            p_meeting_id: meetingId, p_query: null, p_limit: 1, p_offset: 0,
          }, { timeoutMs: 12_000 });
          setEligibleAgendaCount(candidates.total ?? 0);
        } catch {
          setEligibleAgendaCount(null);
        }
      } else {
        setEligibleAgendaCount(null);
      }
      if (["draft","scheduled","ready_to_start"].includes(detail.status)) {
        try { setReadiness(await rpc<MeetingReadiness>("get_meeting_readiness", { p_meeting_id: meetingId }, { timeoutMs: 12_000 })); }
        catch (error) {
          setReadiness(null);
          setNotice({ kind: "error", text: error instanceof Error ? `تعذر فحص جاهزية الاجتماع: ${error.message}` : "تعذر فحص جاهزية الاجتماع." });
        }
      } else setReadiness(null);
      if (["waiting_for_minutes", "waiting_for_approval"].includes(detail.status)) {
        await loadMinutes(meetingId);
      } else {
        setMinutes(null); setMinutesText("");
      }
    } catch (err) {
      const message = err instanceof Error ? err.message : "تعذر تحميل الاجتماع.";
      setDetailError(message);
      setNotice({ kind: "error", text: message });
    } finally {
      if (!background) setDetailLoading(false);
    }
  }

  async function loadMinutes(meetingId: string) {
    setMinutesLoading(true);
    try {
      const result = await rpc<MeetingMinutes | null>("get_meeting_minutes", { p_meeting_id: meetingId });
      setMinutes(result);
      setMinutesText(result?.content_final ?? result?.content_draft ?? "");
    } catch (err) {
      setNotice({ kind: "error", text: err instanceof Error ? err.message : "تعذر تحميل المحضر." });
    } finally { setMinutesLoading(false); }
  }

  async function saveMinutesDraft() {
    if (!selected) return;
    setMinutesLoading(true); setNotice(null);
    try {
      await rpc("save_meeting_minutes_draft", { p_meeting_id: selected.id, p_content: minutesText, p_expected_updated_at: minutes?.updated_at ?? null });
      await loadMinutes(selected.id);
      setNotice({ kind: "success", text: "حُفظت مسودة المحضر مع توثيق آخر تعديل." });
    } catch (err) { setNotice({ kind: "error", text: err instanceof Error ? err.message : "تعذر حفظ المحضر." }); }
    finally { setMinutesLoading(false); }
  }

  async function generateMinutesDraft() {
    if (!selected) return;
    setMinutesLoading(true); setNotice(null);
    try {
      await rpc("generate_meeting_minutes_draft", { p_meeting_id: selected.id });
      await loadMinutes(selected.id);
      setNotice({ kind: "success", text: "جُهزت مسودة مرتبة من الحضور ونتائج بنود الجلسة. راجعها قبل الإرسال." });
    } catch (err) { setNotice({ kind: "error", text: err instanceof Error ? err.message : "تعذر تجهيز مسودة المحضر." }); }
    finally { setMinutesLoading(false); }
  }

  async function submitMinutes() {
    if (!selected || !minutes?.id || !minutes.updated_at) return;
    setMinutesLoading(true); setNotice(null);
    try {
      await rpc("submit_meeting_minutes", { p_meeting_id: selected.id, p_content_final: minutesText, p_expected_updated_at: minutes.updated_at });
      await openDetail(selected.id); await loadMeetings();
      setNotice({ kind: "success", text: "أُرسل المحضر للمصادقة وحددت الجهات المسؤولة تلقائيًا." });
    } catch (err) { setNotice({ kind: "error", text: err instanceof Error ? err.message : "تعذر إرسال المحضر." }); }
    finally { setMinutesLoading(false); }
  }

  // Minutes dialog actions: a failure is shown inside the dialog that raised it.
  async function minutesDialogAction(contract: string, params: Record<string, unknown>, success: string) {
    if (!selected) return;
    setMinutesLoading(true); setNotice(null);
    try {
      await rpc(contract, params);
      await openDetail(selected.id); await loadMeetings();
      setNotice({ kind: "success", text: success });
    } finally { setMinutesLoading(false); }
  }

  function returnMinutes(approval: MinuteApproval, reason: string) {
    return minutesDialogAction("request_minutes_return_v2", { p_approval_id: approval.id, p_reason: reason, p_expected_updated_at: approval.updated_at },
      "أُرسل طلب الإعادة إلى رئيس المجلس. يبقى المحضر للتوقيع حتى يقرر.");
  }

  function decideMinutesReturn(request: MinuteReturnRequest, decision: "accept" | "reject", note: string) {
    return minutesDialogAction("decide_minutes_return_request_v2", { p_request_id: request.id, p_decision: decision, p_note: note || null, p_expected_updated_at: request.updated_at },
      decision === "accept" ? "قُبل الطلب وعاد المحضر للتعديل، وحُفظت التوقيعات السابقة مع نسختها." : "رُفض الطلب وأُبلغ صاحبه بالسبب.");
  }

  function withdrawMinutes(reason: string) {
    return minutesDialogAction("withdraw_minutes_for_edit_v2", { p_meeting_id: selected?.id, p_reason: reason, p_expected_updated_at: minutes?.updated_at ?? null },
      "سُحب المحضر للتعديل، وحُفظت التوقيعات السابقة مع نسختها.");
  }

  function approveMinutesEarly(reason: string) {
    return minutesDialogAction("approve_minutes_before_all_signatures_v2", { p_meeting_id: selected?.id, p_reason: reason, p_expected_updated_at: minutes?.updated_at ?? null },
      "اعتُمد المحضر وأُغلق الاجتماع، وأُبلغ من لم يوقّع بأن له أن يوقّع لاحقاً.");
  }

  function cancelMinutesReturn(request: MinuteReturnRequest) {
    return minutesDialogAction("cancel_minutes_return_request_v2", { p_request_id: request.id, p_expected_updated_at: request.updated_at },
      "سُحب طلب الإعادة.");
  }

  async function signMinutes(approval: MinuteApproval, signature: SignatureStrokes) {
    if (!selected) return;
    setMinutesLoading(true); setNotice(null);
    try {
      await rpc("sign_meeting_minutes_approval", { p_approval_id: approval.id, p_signature_strokes: signature, p_expected_updated_at: approval.updated_at });
      await openDetail(selected.id); await loadMeetings();
      setNotice({ kind: "success", text: "حُفظ توقيعك وربط ببصمة النسخة النهائية للمحضر." });
    } catch (err) { setNotice({ kind: "error", text: err instanceof Error ? err.message : "تعذر توقيع المحضر." }); throw err; }
    finally { setMinutesLoading(false); }
  }

  async function openCreateModal() {
    setCreateModal(true);
    setRecurring(false);
    setRecurrenceFrequency("monthly");
    setSelectedMeetingTypeId("");
    setNotice(null);
    setMeetingOptionsLoading(true);
    try {
      const options = await rpc<MeetingFormOptions>("get_sprint02_form_options");
      setMeetingOptions(options);
      // A regular meeting is the usual choice; with one regular type there is nothing more to pick.
      const regular = (options.meeting_types ?? []).filter((type) => (type.kind ?? "regular") === "regular");
      setMeetingKind("regular");
      setSelectedMeetingTypeId(regular.length === 1 ? regular[0].id : "");
    } catch (err) {
      setMeetingOptions(null);
      setNotice({ kind: "error", text: err instanceof Error ? err.message : "تعذر تحميل الجهات وأنواع الاجتماعات المتاحة." });
    } finally {
      setMeetingOptionsLoading(false);
    }
  }

  function openEditModal() {
    if (!selected || !["draft", "scheduled"].includes(selected.status)) return;
    setNotice(null);
    setEditModal(true);
  }

  async function transitionMeeting(toStatus: string) {
    if (!selected) return false;
    setDetailLoading(true); setNotice(null);
    try {
      const needsReason = toStatus === "cancelled";
      const reason = needsReason ? await requestConfirmation("أدخل سبب الإلغاء (5 أحرف على الأقل):", true) : null;
      if (needsReason && (!reason || reason.trim().length < 5)) { setDetailLoading(false); return false; }
      await rpc("transition_meeting", {
        p_meeting_id: selected.id,
        p_to_status: toStatus,
        p_reason: reason,
        p_expected_updated_at: selected.updated_at ?? null,
      });
      setNotice({ kind: "success", text: `تم تحويل الاجتماع إلى "${statusLabels[toStatus] ?? toStatus}" بنجاح.` });
      await openDetail(selected.id);
      if (!focused) await loadMeetings();
      return true;
    } catch (err) {
      setNotice({ kind: "error", text: err instanceof Error ? err.message : "تعذر التنفيذ." });
      return false;
    } finally {
      setDetailLoading(false);
    }
  }

  async function moveAgendaItem(index: number, direction: -1 | 1) {
    if (!selected?.agenda_items) return;
    const target = index + direction;
    if (target < 0 || target >= selected.agenda_items.length) return;
    const ordered = [...selected.agenda_items];
    [ordered[index], ordered[target]] = [ordered[target], ordered[index]];
    setDetailLoading(true); setNotice(null);
    try {
      await rpc("reorder_agenda_items", { p_meeting_id: selected.id, p_ordered_item_ids: ordered.map((item) => item.id), p_expected_meeting_updated_at: selected.updated_at });
      await openDetail(selected.id);
      setNotice({ kind: "success", text: "حُفظ ترتيب جدول الأعمال." });
    } catch (err) { setNotice({ kind: "error", text: err instanceof Error ? err.message : "تعذر ترتيب جدول الأعمال." }); }
    finally { setDetailLoading(false); }
  }

  async function setAgendaItemDownloads(agendaItemId: string, allowed: boolean, revision: number) {
    if (!selected) return;
    setDownloadState({ pendingItemId: agendaItemId, errorItemId: null, error: null });
    try {
      await rpc("set_agenda_item_downloads_v2", {
        p_agenda_item_id: agendaItemId,
        p_allowed: allowed,
        p_expected_revision: revision,
      });
      await openDetail(selected.id, { background: true });
      setDownloadState({ pendingItemId: null, errorItemId: null, error: null });
      setNotice({ kind: "success", text: allowed ? "فُتح تنزيل مرفقات البند للأعضاء." : "أصبح البند للعرض داخل النظام فقط." });
    } catch (error) {
      setDownloadState({
        pendingItemId: null,
        errorItemId: agendaItemId,
        error: meetingErrorMessage(error, "تعذر حفظ إذن تنزيل المرفقات."),
      });
      await openDetail(selected.id, { background: true });
    }
  }

  async function loadAgendaCandidates(queryOverride?: string) {
    if (!selected) return;
    setAgendaLoading(true);setAgendaSearchNotice(null);
    try {
      const result = await rpc<{ items: AgendaCandidate[]; total?: number; locked?: boolean }>("search_eligible_agenda_topics", {
        p_meeting_id: selected.id, p_query: (queryOverride ?? agendaQuery).trim() || null, p_limit: 100, p_offset: 0,
      });
      setAgendaCandidates(result.items ?? []);
      setEligibleAgendaCount(result.total ?? 0);
      if (result.locked) setNotice({ kind: "error", text: "جدول الأعمال مقفل لأن الاجتماع بدأ. يمكن التعديل فقط في حالة مسودة أو مجدول." });
    } catch (err) {
      const message=meetingErrorMessage(err,"تعذر تحميل الموضوعات المؤهلة. تحقق من الاتصال ثم أعد المحاولة.");
      setAgendaSearchNotice(message);
      setNotice({ kind: "error", text: message });
    } finally { setAgendaLoading(false); }
  }

  async function openAgendaModal() {
    if (!selected) return;
    if (!isAgendaEditable(selected.status)) {
      setNotice({ kind: "error", text: "لا يمكن إضافة موضوعات بعد بدء الاجتماع. اختر اجتماعًا في حالة مسودة أو مجدولًا." });
      return;
    }
    setAgendaModal(true);
    setAgendaCandidates([]);
    setAgendaSelection([]);
    setBulkFailures([]);
    setAgendaQuery("");
    await loadAgendaCandidates("");
  }

  async function addAgendaItem(topicId: string) {
    if (!selected) return;
    if (!isAgendaEditable(selected.status)) {
      setNotice({ kind: "error", text: "لا يمكن إضافة موضوعات بعد بدء الاجتماع. اختر اجتماعًا في حالة مسودة أو مجدولًا." });
      return;
    }
    setDetailLoading(true); setNotice(null);
    try {
      await rpc("add_agenda_item", { p_meeting_id: selected.id, p_topic_id: topicId, p_is_exception: false, p_exception_reason: null });
      await openDetail(selected.id); await loadAgendaCandidates();
      setNotice({ kind: "success", text: "تمت إضافة الموضوع إلى جدول الأعمال." });
    } catch (err) {
      setNotice({ kind: "error", text: meetingErrorMessage(err, "تعذر إضافة الموضوع.") });
    } finally { setDetailLoading(false); }
  }

  function toggleAgendaSelection(topicId: string) {
    setAgendaSelection((current) => current.includes(topicId) ? current.filter((id) => id !== topicId) : [...current, topicId]);
  }

  async function addSelectedAgendaItems() {
    if (!selected || !agendaSelection.length || bulkProgress) return;
    if (!isAgendaEditable(selected.status)) {
      setNotice({ kind: "error", text: "لا يمكن إضافة موضوعات بعد بدء الاجتماع. اختر اجتماعًا في حالة مسودة أو مجدولًا." });
      return;
    }
    const meetingId = selected.id;
    const labels = new Map(agendaCandidates.map((topic) => [topic.id, topic.topic_no ?? topic.title_ar]));
    setBulkFailures([]); setNotice(null);
    setBulkProgress({ done: 0, total: agendaSelection.length });
    try {
      const result = await addAgendaItemsInOrder(agendaSelection,
        async (topicId) => { await rpc("add_agenda_item", { p_meeting_id: meetingId, p_topic_id: topicId, p_is_exception: false, p_exception_reason: null }); },
        (error) => meetingErrorMessage(error, "تعذر إدراج الموضوع."),
        (done, total) => setBulkProgress({ done, total }));
      setAgendaSelection(result.failed.map((failure) => failure.topicId));
      setBulkFailures(result.failed.map((failure) => ({ ...failure, label: labels.get(failure.topicId) ?? "موضوع" })));
      if (result.added.length) setNotice({ kind: "success", text: `أُدرج ${result.added.length} من ${result.added.length + result.failed.length} في جدول الأعمال.` });
      await openDetail(meetingId); await loadAgendaCandidates();
    } finally { setBulkProgress(null); }
  }

  async function removeAgendaItem(agendaItemId: string) {
    if (!selected || !(await requestConfirmation("هل تريد إزالة الموضوع من جدول الأعمال؟"))) return;
    if (!isAgendaEditable(selected.status)) {
      setNotice({ kind: "error", text: "لا يمكن تعديل جدول الأعمال بعد بدء الاجتماع." });
      return;
    }
    setDetailLoading(true); setNotice(null);
    try {
      await rpc("remove_agenda_item", { p_agenda_item_id: agendaItemId, p_reason: "إزالة من جدول الأعمال" });
      await openDetail(selected.id); await loadAgendaCandidates();
      setNotice({ kind: "success", text: "تمت إزالة الموضوع من جدول الأعمال." });
    } catch (err) {
      setNotice({ kind: "error", text: meetingErrorMessage(err, "تعذر إزالة الموضوع.") });
    } finally { setDetailLoading(false); }
  }

  // Uploads one file to a topic; a dropped connection is retried once before it is reported.
  async function uploadTopicFile(topicId: string, file: File) {
    for (let attempt = 1; ; attempt++) {
      const body = new FormData(); body.set("topicId", topicId); body.set("file", file);
      let response: Response;
      try { response = await fetch("/api/admin/topics/upload", { method: "POST", body }); }
      catch { if (attempt < 2) continue; throw new Error("انقطع الاتصال أثناء الرفع؛ تحقق من الشبكة ثم أعد المحاولة"); }
      const result = await response.json().catch(() => null);
      if (!response.ok || !result?.data?.attachment) throw new Error(result?.error?.message ?? "تعذر تأكيد الرفع");
      return;
    }
  }

  async function attachToDirectTopic(topicId: string, file: File) {
    await uploadTopicFile(topicId, file);
    if (selected) setTopicAttachments(await rpc<MeetingTopicAttachment[]>("list_meeting_topic_attachments", { p_meeting_id: selected.id }, { timeoutMs: 12_000 }));
  }

  async function addDirectAgendaTopic(input: { requestId: string; title: string; description: string; priority: "low" | "medium" | "high" | "urgent"; requiresVoting: boolean; files?: File[] }) {
    if (!selected) return;
    setDirectTopicPending(true); setDirectTopicError(null);
    try {
      const created = await rpc<{ topic_id?: string }>("create_direct_agenda_topic_v2", {
        p_meeting_id: selected.id,
        p_title_ar: input.title,
        p_description: input.description || null,
        p_priority: input.priority,
        p_requires_voting: input.requiresVoting,
        p_client_request_id: input.requestId,
      });
      setDirectTopicModal(false);
      // The topic exists from here on; a file that fails is reported, never lost silently.
      const failed: string[] = [];
      for (const file of input.files ?? []) {
        try { await uploadTopicFile(created?.topic_id ?? "", file); }
        catch (error) { failed.push(`${file.name}: ${error instanceof Error ? error.message : "تعذر تأكيد الرفع"}`); }
      }
      await openDetail(selected.id);
      await loadMeetings({ background: true });
      if (failed.length) { setNotice({ kind: "error", text: `أُضيف الموضوع، لكن تعذر رفع ${failed.length} من مرفقاته: ${failed.join("؛ ")}. أعد رفعها بزر «إرفاق ملف» تحت الموضوع في جدول الأعمال.` }); return; }
      setNotice({ kind: "success", text: input.requiresVoting ? "أُضيف الموضوع المباشر مع التصويت إلى جدول الأعمال." : "أُضيف موضوع المناقشة المباشر إلى جدول الأعمال." });
    } catch (err) {
      setDirectTopicError(meetingErrorMessage(err, "تعذر إضافة الموضوع المباشر."));
    } finally { setDirectTopicPending(false); }
  }

  async function performOpenLiveSession(confirmedOffSchedule: boolean) {
    if (!selected) return;
    setStartSessionPending(true); setStartSessionError(null); setNotice(null);
    try {
      await rpc("open_meeting_session", {
        p_meeting_id: selected.id,
        p_expected_updated_at: selected.updated_at,
        p_confirmed_off_schedule: confirmedOffSchedule,
      });
      router.push(`/admin/meetings/${selected.id}/live`);
    } catch (err) {
      const text = err instanceof Error ? err.message : "تعذر بدء الجلسة.";
      if (confirmedOffSchedule) setStartSessionError(text);
      else setNotice({ kind: "error", text });
    } finally {
      setStartSessionPending(false);
    }
  }

  async function openLiveSession() {
    if (!selected) return;
    setStartSessionPending(true); setStartSessionError(null); setNotice(null);
    try {
      const timing = await rpc<MeetingStartTiming>("get_meeting_session_start_timing_v2", { p_meeting_id: selected.id });
      if (timing.requires_confirmation) {
        setStartTiming(timing);
        return;
      }
      await performOpenLiveSession(false);
    } catch (err) {
      setNotice({ kind: "error", text: err instanceof Error ? err.message : "تعذر التحقق من موعد الاجتماع." });
    } finally {
      setStartSessionPending(false);
    }
  }

  async function handleCreate(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setCreating(true); setNotice(null);
    const fd = new FormData(event.currentTarget);
    try {
      const common = {
        p_governance_unit_id: String(fd.get("governance_unit_id") ?? ""),
        p_meeting_type_id: String(fd.get("meeting_type_id") ?? ""),
        p_title_ar: fd.get("title_ar"),
        p_start_time: null,
        p_end_time: null,
        p_location_type: fd.get("location_type") || "onsite",
        p_location_details: fd.get("location_details") || null,
        ...(meetingKind === "extraordinary" ? { p_extraordinary_reason: String(fd.get("extraordinary_reason") ?? "").trim() } : {}),
      };
      const values = recurring ? {
        ...common,
        p_first_date: fd.get("scheduled_date"),
        p_frequency: fd.get("frequency"),
        p_interval_count: Number(fd.get("interval_count") || 1),
        p_occurrence_count: Number(fd.get("occurrence_count") || 2),
      } : {
        ...common,
        p_scheduled_date: fd.get("scheduled_date"),
        p_title_en: null,
        p_client_request_id: crypto.randomUUID(),
      };
      const created = await rpc<{ id: string; occurrences?: Array<{ id: string }> }>("save_meeting_with_quorum_v2", {
        p_action: recurring ? "series" : "create",
        p_values: values,
        p_quorum_percentage: fd.get("quorum_percentage") ? Number(fd.get("quorum_percentage")) : null,
      });
      setCreateModal(false);
      setRecurring(false);
      setRecurrenceFrequency("monthly");
      setSelectedMeetingTypeId("");
      setMeetingKind("regular");
      setNotice({ kind: "success", text: recurring ? "تم إنشاء سلسلة الاجتماعات وجميع مواعيدها بنجاح." : "تم إنشاء الاجتماع بنجاح." });
      await loadMeetings();
      const firstMeetingId = created.occurrences?.[0]?.id ?? created.id;
      if (firstMeetingId) await openDetail(firstMeetingId);
    } catch (err) {
      setNotice({ kind: "error", text: err instanceof Error ? err.message : "تعذر الإنشاء." });
    } finally {
      setCreating(false);
    }
  }

  const loadMeetingsOnFilterChange = useEffectEvent(loadMeetings);
  useEffect(() => {
    if (focused) return;
    const timer = window.setTimeout(() => void loadMeetingsOnFilterChange(), 250);
    return () => {
      window.clearTimeout(timer);
      listRequestRef.current?.abort();
    };
  }, [deferredQuery, fromDate, toDate, focused, activeGroup, unitFilter]);

  async function loadMoreMeetings() {
    if (loadingMore) return;
    setLoadingMore(true); setLoadError(null);
    try {
      const result = await rpc<MeetingSearchResult>("search_meetings_v2", {
        p_query: deferredQuery.trim() || null, p_stage: activeGroup === "all" ? null : activeGroup, p_unit_id: unitFilter || null,
        p_from_date: fromDate || null, p_to_date: toDate || null, p_limit: 50, p_offset: meetings.length,
      }, { timeoutMs: 12_000 });
      setMeetings((current) => [...current, ...(result.items ?? []).filter((item) => !current.some((known) => known.id === item.id))]);
      setTotal(result.total ?? total);
    } catch (error) {
      setLoadError(error instanceof Error ? error.message : "تعذر تحميل المزيد من الاجتماعات.");
    } finally { setLoadingMore(false); }
  }

  useEffect(() => { const timer = window.setTimeout(() => { if (!focused && typeof window.matchMedia === "function" && window.matchMedia("(min-width: 768px)").matches) setViewMode("month"); }, 0); return () => window.clearTimeout(timer); }, [focused]);
  useEffect(() => {
    if (focused) return;
    const timer = window.setTimeout(() => void loadCalendar(), 0);
    return () => window.clearTimeout(timer);
  }, [viewMode, calendarCursor, unitFilter, focused]);
  const openInitialMeeting = useEffectEvent(openDetail);
  useEffect(() => {
    if (!initialMeetingId || initialManagedMeetingRef.current === initialMeetingId) return;
    const timer = window.setTimeout(() => {
      initialManagedMeetingRef.current = initialMeetingId;
      setViewMode("list");
      void openInitialMeeting(initialMeetingId);
    }, 0);
    return () => window.clearTimeout(timer);
  }, [initialMeetingId]);

  const refreshWorkspaceOnReturn = useEffectEvent(() => {
    if (focused) {
      if (selected?.id) void openDetail(selected.id, { background: true });
      return;
    }
    if (listRequestRef.current || Date.now() - lastListSuccessAtRef.current < 30_000) return;
    void loadMeetings({ background: true });
    if (selected?.id) void openDetail(selected.id, { background: true });
  });
  useEffect(() => {
    const refresh = () => refreshWorkspaceOnReturn();
    const refreshVisible = () => { if (document.visibilityState === "visible") refreshWorkspaceOnReturn(); };
    window.addEventListener("focus", refresh);
    document.addEventListener("visibilitychange", refreshVisible);
    return () => {
      window.removeEventListener("focus", refresh);
      document.removeEventListener("visibilitychange", refreshVisible);
    };
  }, []);

  return (
    <div className="space-y-5">
      {confirmation && <Dialog title={confirmation.message} onClose={() => finishConfirmation(null)} footer={<>
        <Button variant="secondary" onClick={() => finishConfirmation(null)}>إلغاء</Button>
        <Button onClick={() => finishConfirmation(confirmation.input ? confirmationValue : "confirmed")}>تأكيد</Button>
      </>}>
        {confirmation.input && <input autoFocus aria-label={confirmation.message} value={confirmationValue} onChange={(event) => setConfirmationValue(event.target.value)} className="min-h-11 w-full rounded-q-control border border-q-border bg-q-surface px-3 text-q-ui text-q-text" />}
      </Dialog>}

      {focused && <div className="flex flex-wrap items-center justify-between gap-3 rounded-q-card border border-q-border bg-q-surface p-4"><div><h2 className="mt-1 text-q-h2 font-bold text-q-text">إدارة جدول الأعمال</h2>
<p className="text-q-caption font-bold text-q-text-2">إعداد الاجتماع</p><p className="mt-1 text-q-ui text-q-text-2">أضف الموضوعات المقترحة أو أنشئ موضوعاً مباشراً لهذا الاجتماع.</p></div><Link href="/admin/meetings" className="inline-flex min-h-11 items-center rounded-q-control border border-q-border px-4 text-q-ui font-bold text-q-link"><ChevronLeft size={18}/>كل الاجتماعات</Link></div>}
      {loadError && (
        <div className="space-y-2">
          <InlineMessage tone="error">{loadError}</InlineMessage>
          <Button variant="secondary" onClick={() => void loadMeetings()} disabled={loading}>
            إعادة تحميل الاجتماعات
          </Button>
        </div>
      )}
      {notice && (
        <div role={notice.kind === "error" ? "alert" : "status"} className={`flex items-center gap-2 rounded-q-control border p-3 text-q-caption font-bold ${notice.kind === "success" ? "border-q-success bg-q-success-soft text-q-success" : "border-q-danger bg-q-danger-soft text-q-danger"}`}>
          {notice.kind === "success" ? <Check size={15} /> : <AlertCircle size={15} />} {notice.text}
        </div>
      )}

      {!focused && <section aria-label="عرض الاجتماعات وتصفيتها" className="space-y-4 rounded-q-card border border-q-border bg-q-surface p-4">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <SegmentedControl label="طريقة عرض الاجتماعات" className="w-full sm:w-auto" value={viewMode} onChange={setViewMode} options={[{ value: "list", label: "القائمة" }, { value: "week", label: "أسبوع" }, { value: "month", label: "شهر" }]}/>
          <div className="flex items-center gap-3">
            <span className="text-q-caption text-q-text-2" role="status">{viewMode === "list" ? `${operationalMeetings.length} اجتماع` : `${visibleCalendarItems.length} اجتماع في الفترة`}</span>
            <Button onClick={() => void openCreateModal()}><Plus size={17} aria-hidden="true"/>إنشاء اجتماع</Button>
          </div>
        </div>
        {/* One set of filters for the list and the calendar alike. On a phone only
            the search stays open; the rest fold behind one button. */}
        <div className="grid gap-3 sm:grid-cols-2 lg:flex lg:flex-wrap lg:items-end">
          <label className="flex min-w-0 flex-col gap-1.5 text-q-caption font-bold text-q-text-2 lg:min-w-64 lg:flex-1">البحث
            <span className="relative">
              <Search size={16} aria-hidden="true" className="pointer-events-none absolute start-3 top-1/2 -translate-y-1/2 text-q-text-3"/>
              <input value={query} onChange={(event) => setQuery(event.target.value)} placeholder="العنوان أو رقم الاجتماع أو المجلس" className={`${filterField} w-full ps-9`}/>
            </span>
          </label>
          <Button variant="secondary" className="sm:hidden" aria-expanded={filtersOpen} aria-controls="meeting-filters" onClick={() => setFiltersOpen((open) => !open)}><SlidersHorizontal size={17} aria-hidden="true"/>{refinements ? `خيارات التصفية (${refinements})` : "خيارات التصفية"}</Button>
          <div id="meeting-filters" className={`${filtersOpen ? "grid" : "hidden"} gap-3 sm:contents`}>
          <label className="flex min-w-0 flex-col gap-1.5 text-q-caption font-bold text-q-text-2">المجلس
            <select value={unitFilter} onChange={(event) => setUnitFilter(event.target.value)} className={`${filterField} lg:min-w-56`}>
              <option value="">كل المجالس المتاحة</option>
              {councilOptions.map(([id, council]) => <option key={id} value={id}>{council.name}{council.status === "inactive" ? " — غير مفعّل" : ""}</option>)}
            </select>
          </label>
          {/* In the list the status tabs below do this; the calendar has no room for them. */}
          {viewMode !== "list" && <label className="flex min-w-0 flex-col gap-1.5 text-q-caption font-bold text-q-text-2">الحالة
            <select value={activeGroup} onChange={(event) => { setActiveGroup(event.target.value); setSelected(null); }} className={`${filterField} lg:min-w-48`}>
              <option value="all">كل الحالات</option>
              {meetingGroups.map((group) => <option key={group.key} value={group.key}>{group.label}</option>)}
            </select>
          </label>}
          {viewMode === "list" && <>
            <label className="flex min-w-0 flex-col gap-1.5 text-q-caption font-bold text-q-text-2">من تاريخ<input type="date" value={fromDate} onChange={(event) => setFromDate(event.target.value)} className={filterField}/></label>
            <label className="flex min-w-0 flex-col gap-1.5 text-q-caption font-bold text-q-text-2">إلى تاريخ<input type="date" value={toDate} onChange={(event) => setToDate(event.target.value)} className={filterField}/></label>
          </>}
          </div>
          {filtersActive && <Button variant="ghost" onClick={() => { setQuery(""); setFromDate(""); setToDate(""); setUnitFilter(""); setActiveGroup("all"); }}>مسح الفلاتر</Button>}
        </div>
      </section>}

      {viewMode === "list" ? <>
      {!focused && <nav className="flex flex-wrap gap-2" aria-label="حالات الاجتماعات">
        {[{ key: "all", label: "كل الاجتماعات" }, ...meetingGroups].map((group) => {
          // Counted on the server across every meeting the filters match.
          const count = group.key === "all"
            ? Object.entries(stageCounts).filter(([stage]) => stage !== "future").reduce((sum, [, value]) => sum + value, 0)
            : stageCounts[group.key] ?? 0;
          const active = activeGroup === group.key;
          return <Button variant="ghost" key={group.key} type="button" aria-pressed={active} onClick={() => { setActiveGroup(group.key); setSelected(null); }}
            className={cn("inline-flex min-h-11 shrink-0 items-center gap-2 rounded-q-control border px-4 font-sans text-q-ui font-bold transition-colors", active ? "border-q-primary bg-q-primary text-q-on-primary" : "border-q-border bg-q-surface text-q-text hover:bg-q-surface-2", !count && !active && "text-q-text-3 max-sm:hidden")}>
            {group.label}
            <span className={cn("min-w-6 rounded-full px-1.5 text-center text-q-caption", active ? "bg-q-on-primary/20" : "bg-q-surface-2 text-q-text-2")}>{count}</span>
          </Button>;
        })}
      </nav>}

      {!focused && series.length > 0 && (activeGroup === "all" || activeGroup === "upcoming") && <Card className="space-y-3">
        <div className="flex items-center justify-between gap-3"><h2 className="m-0 text-q-h3 font-bold">الاجتماعات الدورية</h2><Badge tone="info">{series.length} سلسلة</Badge></div>
        <div className="grid gap-3 lg:grid-cols-2">{series.map((item) => <details key={item.id} className="group rounded-q-control border border-q-border bg-q-surface">
          <summary className="flex min-h-11 cursor-pointer list-none items-center justify-between gap-3 p-3">
            <span className="min-w-0"><span className="block text-q-ui font-bold text-q-text">{item.title_ar}</span><span className="block text-q-caption text-q-text-2">{frequencyLabels[item.frequency] ?? "دورية"}{item.frequency === "custom" ? ` · كل ${item.interval_count} يوم` : ""} · {item.occurrence_count} اجتماعات</span></span>
            <ChevronLeft size={18} aria-hidden="true" className="shrink-0 text-q-text-2 transition-transform group-open:-rotate-90"/>
          </summary>
          <ul className="m-0 list-none divide-y divide-q-border border-t border-q-border p-0">{item.occurrences.map((occurrence) => <li key={occurrence.meeting_id}>
            <Button variant="ghost" type="button" onClick={() => router.push(`/admin/meetings/${occurrence.meeting_id}`)} className="flex min-h-11 w-full items-center justify-between gap-3 px-3 py-2 text-start ">
              <span className="text-q-caption font-bold text-q-text">الاجتماع {occurrence.occurrence_number} · {occurrence.scheduled_date}</span>
              <Badge tone={statusTone[occurrence.status] ?? "neutral"}>{statusLabels[occurrence.status] ?? "اجتماع"}</Badge>
            </Button>
          </li>)}</ul>
        </details>)}</div>
      </Card>}

      <div className={cn("grid items-start gap-5", !focused && selected && "xl:grid-cols-[minmax(0,1fr)_minmax(0,1.15fr)]")}>
        <div className={cn("space-y-4", focused && "hidden")}>
          {activeGroup === "archived" && !focused && <MeetingArchivePolicy/>}
          {activeGroup === "future" && !focused && <InlineMessage tone="info">اجتماعات دورات لم تبدأ فترة إعدادها بعد. يمكن الاطلاع عليها، ويُفتح إعدادها ودعواتها وجلستها عند بداية دورتها.</InlineMessage>}
          {refreshing && !loading && <p role="status" className="m-0 rounded-q-control bg-q-surface-2 px-3 py-2 text-q-caption text-q-text-2">جارٍ تحديث الاجتماعات في الخلفية…</p>}
          {loading ? (
            <Card aria-busy="true" className="grid min-h-72 place-items-center"><p role="status" className="m-0 flex items-center gap-2 text-q-ui text-q-text-2"><LoaderCircle className="animate-spin text-q-link" size={20} aria-hidden="true"/>جارٍ تحميل الاجتماعات…</p></Card>
          ) : operationalMeetings.length === 0 ? (
            <Card className="grid min-h-72 place-items-center text-center">
              <div>
                <CalendarDays className="mx-auto text-q-text-3" size={32} aria-hidden="true"/>
                <h2 className="m-0 mt-3 text-q-h3 font-bold">{filtersActive ? "لا توجد اجتماعات" : "لا توجد اجتماعات حالية"}</h2>
                <p className="m-0 mt-1 text-q-ui text-q-text-2">{filtersActive ? "لا يطابق الفلاترَ المختارة أيُّ اجتماع." : (stageCounts.future ?? 0) > 0 ? `يوجد ${stageCounts.future} اجتماع مستقبلي في تبويب «المستقبلية»؛ يُفتح إعداده عند بداية دورته.` : "ابدأ بإنشاء اجتماع لمجلسك."}</p>
              </div>
            </Card>
          ) : groupedMeetings(operationalMeetings, today).filter((group) => activeGroup === "all" || group.key === activeGroup).map((group) => <section key={group.key} aria-labelledby={`meeting-group-${group.key}`} className="overflow-hidden rounded-q-card border border-q-border bg-q-surface">
            <header className="flex items-center justify-between gap-3 border-b border-q-border px-4 py-3">
              <h2 id={`meeting-group-${group.key}`} className="m-0 text-q-ui font-bold text-q-text">{group.label}</h2>
              <span className="text-q-caption text-q-text-2">{group.meetings.length} اجتماع</span>
            </header>
            {group.key === "archived" ? archiveShelves(group.meetings).map((shelf) => <div key={shelf.key}>
              <h3 className="m-0 border-b border-q-border bg-q-surface-2 px-4 py-2 text-q-caption font-bold text-q-text-2">{shelf.label}</h3>
              <ul className="m-0 list-none divide-y divide-q-border p-0">{shelf.meetings.map((meeting) => <li key={meeting.id}><MeetingRow meeting={meeting} today={today} onOpen={() => router.push(`/admin/meetings/${meeting.id}`)}/></li>)}</ul>
            </div>) : <ul className="m-0 list-none divide-y divide-q-border p-0">{group.meetings.map((meeting) => <li key={meeting.id}><MeetingRow meeting={meeting} today={today} onOpen={() => router.push(`/admin/meetings/${meeting.id}`)}/></li>)}</ul>}
          </section>)}
          {!loading && meetings.length > 0 && meetings.length < total && <div className="flex flex-wrap items-center justify-center gap-3">
            <span className="text-q-caption text-q-text-2">يُعرض {meetings.length} من {total}</span>
            <Button variant="secondary" pending={loadingMore} pendingLabel="جارٍ التحميل…" onClick={() => void loadMoreMeetings()}>عرض المزيد</Button>
          </div>}
        </div>

        {/* Detail Panel */}
        {selected ? <div className={cn("scroll-mt-5 overflow-hidden rounded-q-card border border-q-border bg-q-surface", !focused && "xl:sticky xl:top-4 xl:max-h-[calc(100vh-2rem)] xl:overflow-y-auto")}>
          {detailLoading ? (
            <div className="grid min-h-[400px] place-items-center"><LoaderCircle className="animate-spin text-q-link" size={28} /></div>
          ) : (
            <div className="divide-y divide-q-border">
              <div className="p-5">
                <Badge className="mb-2" tone={statusTone[selected.status] ?? "neutral"}>{statusLabels[selected.status] ?? "اجتماع"}</Badge>
                <h2 className="text-q-h3 font-bold text-q-text">{selected.title_ar}</h2>
                <p className="mt-1 text-q-caption text-q-text-2">{selected.meeting_no ?? selected.id}</p>
                {!isAgendaEditable(selected.status) && <p className={`mt-3 rounded-q-control px-3 py-2 text-q-caption font-bold leading-5 ${["closed", "archived"].includes(selected.status) ? "bg-q-success-soft text-q-success" : "bg-q-warning-soft text-q-warning"}`}>{agendaLockMessage(selected.status)}</p>}
                <div className="mt-3 grid grid-cols-2 gap-2 text-q-caption">
                  <div className="flex items-center gap-1.5 text-q-text-2"><Calendar size={13} /> {meetingScheduleLabel(selected)}</div>
                  <div className="flex items-center gap-1.5 text-q-text-2"><Clock size={13} /> {meetingTimeLabel(selected)}</div>
                  <div className="flex items-center gap-1.5 text-q-text-2"><MapPin size={13} /> {meetingLocationLabel(selected, "—")}</div>
                  <div className="flex flex-wrap items-center gap-1.5 text-q-text-2"><Users size={13} /> {selected.unit_name_ar ?? selected.governance_unit_name_ar ?? "—"}{selected.governance_unit_status === "inactive" && <Badge tone="warning">المجلس غير مفعّل</Badge>}</div>
                </div>
              </div>

              {["closed", "archived"].includes(selected.status) ? <CompletedMeetingSummary meeting={selected} attachments={topicAttachments} /> : <MeetingAgendaPanel
                meetingId={selected.id}
                items={selected.agenda_items ?? []}
                structure={agendaStructure}
                attachments={topicAttachments}
                editable={Boolean(selected.capabilities?.can_manage_agenda && isAgendaEditable(selected.status))}
                busy={detailLoading}
                eligibleCount={(eligibleAgendaCount ?? selected.submitted_suggestions?.total ?? 0) + (selected.scheduled_suggestions?.length ?? 0)}
                canAddDirect={selected.capabilities?.can_add_direct_topic}
                onAddProposals={() => void openAgendaModal()}
                onAddDirect={() => { setDirectTopicError(null); setDirectTopicModal(true); }}
                onMove={(index, direction) => void moveAgendaItem(index, direction)}
                onRemove={(id) => void removeAgendaItem(id)}
                onAttachToDirectTopic={attachToDirectTopic}
                onEditInstructions={selected.capabilities?.can_edit_topic_instructions?item=>{if(item.topic)setInstructionTarget({topicId:item.topic.id,title:item.topic.title_ar,text:item.discussion_instructions??"",updatedAt:item.updated_at});}:undefined}
                downloadState={{...downloadState,onChange:(agendaItemId,allowed,revision)=>void setAgendaItemDownloads(agendaItemId,allowed,revision)}}
              />}

              {readiness && ["draft","scheduled","ready_to_start"].includes(selected.status) && <div className="p-5"><h3 className="mb-3 text-q-caption font-bold text-q-text">جاهزية الاجتماع</h3><div className="grid gap-2 sm:grid-cols-2">{readiness.checks.map((check) => <div key={check.code} className={`flex items-center gap-2 rounded-q-control border px-3 py-2 text-q-caption font-bold ${check.complete ? "border-q-success bg-q-success-soft text-q-success" : "border-q-warning bg-q-warning-soft text-q-warning"}`}><span className={`grid h-5 w-5 place-items-center rounded-full ${check.complete ? "bg-q-success text-q-on-primary" : "bg-q-warning text-q-on-primary"}`}>{check.complete ? "✓" : "!"}</span><span>{check.label}{typeof check.count === "number" ? ` (${check.count})` : ""}</span></div>)}</div></div>}

              {(["waiting_for_minutes", "waiting_for_approval"].includes(selected.status)) && (
                <div className="p-5"><MeetingMinutesWorkspace meeting={selected} minutes={minutes} text={minutesText} loading={minutesLoading} onTextChange={setMinutesText} onGenerate={() => void generateMinutesDraft()} onSave={() => void saveMinutesDraft()} onSubmit={() => void submitMinutes()} onSign={signMinutes} onReturn={returnMinutes} onDecideReturn={decideMinutesReturn} onWithdraw={withdrawMinutes} onApproveEarly={approveMinutesEarly} onCancelReturn={cancelMinutesReturn} /></div>
              )}

              {/* Transition Actions */}
              <div className="flex flex-wrap gap-2 p-5">
                {["draft", "scheduled"].includes(selected.status) && selected.capabilities?.can_manage && <Button variant="secondary" onClick={openEditModal}><Clock size={18} /> موعد الجلسة ومكانها</Button>}
                {(["waiting_for_minutes", "waiting_for_approval", "closed", "archived"].includes(selected.status)) && <Link href={`/admin/meetings/${selected.id}/minutes`} className="flex items-center gap-1.5 rounded-q-control bg-q-primary px-4 py-2.5 text-q-caption font-bold text-q-on-primary "><FileText size={14} />{["closed", "archived"].includes(selected.status) ? "عرض المحضر النهائي والتواقيع" : "فتح مساحة المحضر والمصادقات"}</Link>}
                {(selected.capabilities?.can_schedule || (selected.status === "draft" && selected.capabilities?.can_manage && selected.schedule_date_confirmed === false)) && <div><Button pending={detailLoading} disabled={selected.schedule_date_confirmed === false} onClick={() => transitionMeeting("scheduled")}><Play size={14}/>جدولة</Button>{selected.schedule_date_confirmed === false && <p className="mt-2 text-q-caption text-q-text-2">حدد يوم الاجتماع ووقتي البداية والنهاية من تعديل الاجتماع أولاً.</p>}</div>}
                {selected.status === "scheduled" && <>{selected.capabilities?.can_send_invitations && <Button variant="secondary" type="submit" onClick={() => setInvitationModal(true)} disabled={detailLoading || !readiness?.ready} title={!readiness?.ready ? "أكمل متطلبات الجاهزية أولاً" : selected.invitation_summary?.prepared ? "عرض الدعوة المجهزة" : "تجهيز دعوات أعضاء المجلس"} className="flex items-center gap-1.5 rounded-q-control border px-3 py-2 font-bold disabled:opacity-40"><Users size={14} /> {selected.invitation_summary?.prepared ? "عرض الدعوة" : "تجهيز الدعوات"}</Button>}{selected.capabilities?.can_prepare_session && <Button variant="secondary" disabled={detailLoading || !readiness?.ready} onClick={() => setPreparationConfirmationOpen(true)}>اعتماد جدول الأعمال وتجهيز الاجتماع للبدء</Button>}</>}
                {selected.capabilities?.can_start_session && <Button variant="success" pending={startSessionPending} pendingLabel="جارٍ التحقق من الموعد…" onClick={() => void openLiveSession()}><Play size={14} /> بدء الجلسة</Button>}
                {selected.status === "in_progress" && <Link href={`/admin/meetings/${selected.id}/live`} className="flex items-center gap-1.5 rounded-q-control bg-q-success px-3 py-2 text-q-caption font-bold text-q-on-primary"><Play size={14} /> متابعة الجلسة الحية</Link>}
                {selected.status === "waiting_for_minutes" && <span className="rounded-q-control bg-q-warning-soft px-3 py-2 text-q-caption font-bold text-q-warning">أكمل المحضر وأرسله للمصادقة من القسم أعلاه.</span>}
                {selected.capabilities?.can_cancel && <Button variant="secondary" type="submit" onClick={() => void transitionMeeting("cancelled")} className="rounded-q-control border px-3 py-2 font-bold ">إلغاء الاجتماع</Button>}
                {selected.capabilities?.can_archive && <Button variant="secondary" type="submit" onClick={() => void transitionMeeting("archived")} className="rounded-q-control border px-3 py-2 font-bold ">أرشفة الاجتماع</Button>}
              </div>
            </div>
          )}
        </div> : <div className={`${focused ? "grid" : "hidden xl:grid xl:sticky xl:top-4"} min-h-[360px] place-items-center rounded-q-card border border-dashed border-q-border bg-q-surface p-8 text-center`}><div>{focused && detailLoading ? <LoaderCircle className="mx-auto animate-spin text-q-link" size={28}/> : <CalendarDays className="mx-auto text-q-text-3" size={28}/>}<h2 className="mt-4 text-q-h3 font-bold text-q-text">{focused ? detailLoading ? "جارٍ فتح جدول أعمال الاجتماع…" : detailError ? "تعذر فتح الاجتماع" : "لم تُحمّل بيانات الاجتماع" : "اختر اجتماعاً لعرض تفاصيله"}</h2><p className="mx-auto mt-2 max-w-xs text-q-caption leading-6 text-q-text-2">{focused ? detailLoading ? "تُحمّل صلاحيات الاجتماع وموضوعاته المقترحة الآن." : detailError ?? "أعد المحاولة لتحميل بيانات الاجتماع." : "اضغط على أي بطاقة من القائمة، وستظهر هنا بيانات الموعد وجدول الأعمال والجاهزية والإجراءات المتاحة دون الانتقال إلى أسفل الصفحة."}</p>{focused && !detailLoading && <Button className="mt-4" variant="secondary" onClick={() => initialMeetingId && void openDetail(initialMeetingId)}>إعادة المحاولة</Button>}</div></div>}
      </div>
      </> : <MeetingsCalendar items={visibleCalendarItems} cursor={calendarCursor} mode={viewMode} loading={calendarLoading} onCursorChange={setCalendarCursor} onOpen={(meetingId) => router.push(`/admin/meetings/${meetingId}`)} onShowDay={(day) => { setCalendarCursor(day); setViewMode("week"); }} />}

      {agendaModal && selected && <Dialog title="الموضوعات المقترحة" description={`${(eligibleAgendaCount ?? agendaCandidates.length) + (selected.scheduled_suggestions?.length ?? 0)} موضوعات وصلت إلى ${selected.unit_name_ar ?? selected.governance_unit_name_ar ?? "هذا المجلس"} وأصبحت مؤهلة للإدراج`} size="lg" scrollContent onClose={()=>setAgendaModal(false)} closeDisabled={agendaLoading || Boolean(bulkProgress)} footer={<div className="flex flex-wrap items-center gap-3">
        <Button disabled={!agendaSelection.length || agendaLoading} pending={Boolean(bulkProgress)} pendingLabel={bulkProgress ? `جارٍ الإدراج ${bulkProgress.done} من ${bulkProgress.total}…` : undefined} onClick={()=>void addSelectedAgendaItems()}>{agendaSelection.length ? `إدراج المحدد (${agendaSelection.length})` : "حدّد موضوعات لإدراجها"}</Button>
        <Button variant="secondary" disabled={agendaLoading || Boolean(bulkProgress)} onClick={()=>setAgendaModal(false)}>إغلاق</Button>
      </div>}>
        <div className="flex flex-col gap-4">
          <ScheduledAgendaSuggestions items={selected.scheduled_suggestions ?? []} onPrepare={(item) => { setAgendaModal(false); setScheduledProposal(item); }}/>
          <div className="flex flex-col gap-3 rounded-q-card bg-q-surface-2 p-3 sm:flex-row">
            <label className="flex min-h-11 min-w-0 flex-1 items-center gap-2 rounded-q-control border border-q-border bg-q-surface px-3"><Search className="shrink-0 text-q-text-3" size={19}/><span className="sr-only">البحث في الموضوعات المقترحة</span><input autoFocus value={agendaQuery} onChange={(event)=>setAgendaQuery(event.target.value)} onKeyDown={(event)=>{if(event.key==="Enter")void loadAgendaCandidates();}} placeholder="اسم الموضوع أو رقمه" className="min-w-0 flex-1 bg-transparent text-q-ui text-q-text outline-none placeholder:text-q-text-3"/></label>
            <Button pending={agendaLoading} onClick={()=>void loadAgendaCandidates()}>بحث</Button>
          </div>
          {agendaSearchNotice&&<InlineMessage tone="error">{agendaSearchNotice}</InlineMessage>}
          {agendaLoading?<div className="grid min-h-48 place-items-center"><div className="text-center"><LoaderCircle className="mx-auto animate-spin text-q-link" size={28}/><p className="mt-3 text-q-ui font-bold">جاري تحديث المقترحات…</p></div></div>:agendaCandidates.length?<div className="flex flex-col gap-3">
            {bulkFailures.length>0&&<InlineMessage tone="error">{`لم يُدرج ${bulkFailures.length}: `}{bulkFailures.map((failure)=>`${failure.label} — ${failure.message}`).join("؛ ")}</InlineMessage>}
            <div className="flex flex-wrap items-center justify-between gap-3 rounded-q-control border border-q-border bg-q-surface px-4 py-3">
              <label className="flex cursor-pointer items-center gap-3 text-q-ui font-bold text-q-text"><input type="checkbox" className="h-5 w-5 accent-q-primary" disabled={Boolean(bulkProgress)} checked={agendaCandidates.every((topic)=>agendaSelection.includes(topic.id))} onChange={(event)=>setAgendaSelection(event.target.checked?[...agendaSelection,...agendaCandidates.map((topic)=>topic.id).filter((id)=>!agendaSelection.includes(id))]:[])}/>{`تحديد الكل (${agendaCandidates.length})`}</label>
              <span className="text-q-caption text-q-text-2">{agendaSelection.length?`حُدّد ${agendaSelection.length}؛ تُدرج بترتيب التحديد`:"حدّد الموضوعات ثم اضغط «إدراج المحدد»، أو افتح التفاصيل لموضوع واحد"}</span>
            </div>
            <ul className="grid gap-4">{agendaCandidates.map(topic=><li key={topic.id}><AgendaCandidateCard item={topic} busy={detailLoading||Boolean(bulkProgress)} selected={agendaSelection.includes(topic.id)} onToggle={toggleAgendaSelection} onReview={(item)=>{setAgendaModal(false);setCandidateTarget(item);}}/></li>)}</ul>
          </div>:(selected.scheduled_suggestions?.length ?? 0)===0?<div className="rounded-q-card border border-dashed border-q-border p-6 text-center"><Search className="mx-auto text-q-text-3" size={28}/><h3 className="mt-3 text-q-h3 font-bold">لا توجد موضوعات مؤهلة حاليًا</h3><p className="mx-auto mt-2 max-w-lg text-q-ui leading-7 text-q-text-2">يظهر الموضوع عندما تصل مرحلته إلى هذا المجلس، يعتمد محضر المجلس السابق إن وجد، ولا يكون مرتبطًا باجتماع آخر مفتوح.</p><Link href="/admin/topics" className="mt-4 inline-flex min-h-11 items-center rounded-q-control border border-q-primary px-4 text-q-ui font-bold text-q-link">فتح الموضوعات والتحقق من المسار</Link></div>:null}
        </div>
      </Dialog>}
      {scheduledProposal && selected?.governance_unit_id && <ScheduledAgendaProposalDialog
        meetingId={selected.id}
        unitId={selected.governance_unit_id}
        item={scheduledProposal}
        onClose={() => setScheduledProposal(null)}
        onCompleted={() => {
          const meetingId = selected.id;
          setScheduledProposal(null);
          setNotice({ kind: "success", text: "تم إنشاء الموضوع وإضافته إلى جدول الأعمال مع مرفقاته." });
          void openDetail(meetingId);
        }}
      />}
      {directTopicModal && selected && <DirectAgendaTopicDialog
        pending={directTopicPending}
        error={directTopicError}
        onClose={() => { if (!directTopicPending) { setDirectTopicModal(false); setDirectTopicError(null); } }}
        onSubmit={addDirectAgendaTopic}
      />}

      {/* Create Meeting Modal */}
      {invitationModal && selected && selected.updated_at && <InvitationTimingDialog key={selected.id} meetingId={selected.id} expectedUpdatedAt={selected.updated_at} startTime={selected.start_time} endTime={selected.end_time} invitationSummary={selected.invitation_summary} onClose={() => setInvitationModal(false)} onSent={() => { void openDetail(selected.id); }} />}
      {startTiming && <MeetingStartConfirmationDialog
        timing={startTiming}
        pending={startSessionPending}
        error={startSessionError}
        onClose={() => { if (!startSessionPending) { setStartTiming(null); setStartSessionError(null); } }}
        onConfirm={() => void performOpenLiveSession(true)}
      />}
      {preparationConfirmationOpen && <MeetingPreparationConfirmationDialog
        pending={detailLoading}
        error={notice?.kind === "error" ? notice.text : null}
        onClose={() => { if (!detailLoading) { setPreparationConfirmationOpen(false); setNotice(null); } }}
        onConfirm={() => void (async () => { if (await transitionMeeting("ready_to_start")) setPreparationConfirmationOpen(false); })()}
      />}
      {candidateTarget && selected && (
        <AgendaCandidateDetailsDialog
          candidate={candidateTarget}
          meetingId={selected.id}
          busy={detailLoading}
          onClose={() => setCandidateTarget(null)}
          onReturned={() => {
            setCandidateTarget(null);
            setNotice({ kind: "success", text: "أُعيد الموضوع إلى المجلس السابق مع حفظ السبب في مساره." });
            void loadAgendaCandidates();
            void openDetail(selected.id);
          }}
          actionLabel={selected.capabilities?.can_edit_topic_instructions ? "مراجعة التعليمات والإدراج" : "إدراج في هذا الاجتماع"}
          onReview={(item) => {
            setCandidateTarget(null);
            if (selected.capabilities?.can_edit_topic_instructions) {
              setInstructionTarget({ topicId: item.id, title: item.title_ar, text: item.discussion_instructions ?? "" });
            } else {
              void addAgendaItem(item.id);
            }
          }}
        />
      )}
      {createModal && (
        <div className="fixed inset-0 z-50 grid place-items-center overflow-y-auto bg-q-scrim p-4" role="dialog" aria-modal="true" aria-label="إنشاء اجتماع جديد">
          <form onSubmit={handleCreate} className="flex max-h-[92vh] w-full max-w-lg flex-col overflow-hidden rounded-q-card bg-q-surface shadow-2xl">
            <div className="flex items-center justify-between border-b border-q-border px-6 py-5">
              <div className="flex items-center gap-3">
                <span className="grid h-10 w-10 place-items-center rounded-q-control bg-q-surface-2 text-q-link"><Calendar size={20} /></span>
                <div><h2 className="text-q-h3 font-bold text-q-text">إنشاء اجتماع جديد</h2><p className="text-q-caption text-q-text-2">حدد بيانات الاجتماع وموعده ومكانه.</p></div>
              </div>
              <Button variant="ghost" type="button" onClick={() => setCreateModal(false)} className=" "><X size={20} /></Button>
            </div>
            <div className="grid overflow-y-auto gap-4 p-6">
              {notice?.kind === "error" && <p role="alert" className="rounded-q-control border border-q-danger bg-q-danger-soft p-3 text-q-ui text-q-danger">{notice.text}</p>}
              <p className="text-q-caption leading-6 text-q-text-2">يُحدد وقت البداية والنهاية عند تجهيز الدعوات، وليس عند إنشاء الاجتماع.</p>
              <MeetingQuorumField disabled={creating}/>
              <fieldset className="grid gap-3 rounded-q-card border border-q-border p-4">
                <legend className="px-2 text-q-ui font-bold text-q-text">نوع الاجتماع *</legend>
                {([
                  { kind: "regular" as const, title: "اجتماع محوكم", text: "ضمن خطة دورة المجلس. يُدرج فيه أي موضوع: موضوعات مسارات المجالس والموضوعات المباشرة." },
                  { kind: "extraordinary" as const, title: "اجتماع استثنائي", text: "اجتماع طارئ خارج خطة الدورة، بسبب مكتوب. لا تنطبق عليه مواعيد الدورة، ولا يُنشأ كسلسلة." },
                ]).map((option) => <label key={option.kind} className="flex cursor-pointer items-start gap-3 rounded-q-control border border-q-border bg-q-surface p-3 has-[:checked]:border-q-primary has-[:checked]:bg-q-surface-2">
                  <input type="radio" name="meeting_kind" value={option.kind} checked={meetingKind === option.kind} disabled={!kindTypes(option.kind).length}
                    onChange={() => { setMeetingKind(option.kind); const types = kindTypes(option.kind); setSelectedMeetingTypeId(types.length === 1 ? types[0].id : ""); if (option.kind === "extraordinary") setRecurring(false); }}
                    className="mt-1 h-5 w-5 accent-q-primary"/>
                  <span><strong className="block text-q-ui text-q-text">{option.title}</strong><span className="mt-1 block text-q-caption leading-6 text-q-text-2">{option.text}</span>
                    {!kindTypes(option.kind).length && !meetingOptionsLoading && <span className="mt-1 block text-q-caption font-bold text-q-warning">لا يوجد نوع نشط من هذا الصنف؛ أضفه من «أنواع الاجتماعات».</span>}</span>
                </label>)}
                {meetingKind === "extraordinary" && <label><span className="mb-1.5 block text-q-caption font-bold text-q-text-2">سبب الانعقاد الطارئ *</span>
                  <textarea required minLength={5} maxLength={1000} name="extraordinary_reason" rows={2} placeholder="مثال: قرار عاجل يتعلق بالعام الدراسي لا يحتمل انتظار اجتماع الدورة" className="w-full rounded-q-control border border-q-border bg-q-surface p-3 text-q-ui outline-none focus:border-q-primary"/></label>}
              </fieldset>
              <label><span className="mb-1.5 block text-q-caption font-bold text-q-text-2">المجلس أو الجهة *</span><select required name="governance_unit_id" disabled={meetingOptionsLoading || !(meetingOptions?.meeting_units?.length)} className="h-11 w-full rounded-q-control border border-q-border bg-q-surface px-3 text-q-ui outline-none focus:border-q-primary disabled:cursor-not-allowed disabled:bg-q-surface-2"><option value="">{meetingOptionsLoading ? "جارٍ تحميل الجهات…" : meetingOptions?.meeting_units?.length ? "اختر المجلس أو الجهة" : "لا توجد جهة متاحة ضمن صلاحياتك"}</option>{meetingOptions?.meeting_units?.map((unit) => <option key={unit.id} value={unit.id}>{unit.name_ar}{unit.status === "inactive" ? " — غير مفعّل" : ""}</option>)}</select><small className="mt-1 block text-q-caption text-q-text-2">تظهر الجهات التي تملك صلاحية إنشاء اجتماع فيها فقط، وتُميّز الجهة غير المفعّلة صراحةً.</small></label>
              {kindTypes(meetingKind).length > 1
                ? <label><span className="mb-1.5 block text-q-caption font-bold text-q-text-2">صنف الاجتماع *</span><select required name="meeting_type_id" value={selectedMeetingTypeId} onChange={(event) => { const meetingTypeId = event.target.value; setSelectedMeetingTypeId(meetingTypeId); const meetingType = meetingOptions?.meeting_types?.find((type) => type.id === meetingTypeId); if (meetingKind === "regular" && meetingType?.name_ar.includes("دوري")) setRecurring(true); }} disabled={meetingOptionsLoading} className="h-11 w-full rounded-q-control border border-q-border bg-q-surface px-3 text-q-ui outline-none focus:border-q-primary disabled:cursor-not-allowed disabled:bg-q-surface-2"><option value="">اختر صنف الاجتماع</option>{kindTypes(meetingKind).map((type) => <option key={type.id} value={type.id}>{type.name_ar}</option>)}</select></label>
                : <input type="hidden" name="meeting_type_id" value={selectedMeetingTypeId} />}
              <label><span className="mb-1.5 block text-q-caption font-bold text-q-text-2">عنوان الاجتماع *</span><input required name="title_ar" placeholder="مثال: الاجتماع الثالث لمجلس القسم" className="h-11 w-full rounded-q-control border border-q-border px-3 text-q-ui outline-none focus:border-q-primary" /></label>
              {meetingKind === "regular" && <><label className={`flex cursor-pointer items-center justify-between rounded-q-card border p-4 transition ${recurring ? "border-q-primary bg-q-surface-2 ring-2 ring-q-primary/20" : "border-q-border bg-q-surface-2"}`}><span><strong className="block text-q-caption text-q-text-2">تفعيل التكرار التلقائي</strong><small className="mt-1 block text-q-caption text-q-text-2">ينشئ النظام جميع مواعيد الدورة ويربطها في سلسلة واحدة.</small></span><span className={`relative h-6 w-11 rounded-full transition ${recurring ? "bg-q-primary" : "bg-q-neutral-soft"}`}><input aria-label="تفعيل الاجتماع الدوري" type="checkbox" checked={recurring} onChange={(event) => setRecurring(event.target.checked)} className="sr-only"/><span className={`absolute top-1 h-4 w-4 rounded-full bg-q-surface shadow transition ${recurring ? "right-6" : "right-1"}`}/></span></label>
              {recurring && <div className="grid gap-3 rounded-q-card border border-q-border bg-q-surface-2 p-4 sm:grid-cols-3"><label><span className="mb-1.5 block text-q-caption font-bold text-q-text-2">دورة الاجتماع</span><select name="frequency" value={recurrenceFrequency} onChange={(event) => setRecurrenceFrequency(event.target.value as MeetingSeries["frequency"])} className="h-11 w-full rounded-q-control border border-q-border bg-q-surface px-3 text-q-ui"><option value="weekly">أسبوعية</option><option value="monthly">شهرية</option><option value="quarterly">ربعية (كل 3 أشهر)</option><option value="semiannual">نصف سنوية (كل 6 أشهر)</option><option value="annual">سنوية</option><option value="custom">مخصصة</option></select></label>{recurrenceFrequency === "custom" ? <label><span className="mb-1.5 block text-q-caption font-bold text-q-text-2">التكرار كل كم يوم؟</span><input name="interval_count" type="number" min="1" max="365" defaultValue="14" className="h-11 w-full rounded-q-control border border-q-border px-3 text-q-ui" /></label> : <input type="hidden" name="interval_count" value="1"/>}<label><span className="mb-1.5 block text-q-caption font-bold text-q-text-2">عدد الاجتماعات</span><input name="occurrence_count" type="number" min="2" max="36" defaultValue="6" className="h-11 w-full rounded-q-control border border-q-border px-3 text-q-ui" /></label><p className="self-end text-q-caption leading-5 text-q-text-2">سيبدأ التكرار من تاريخ أول اجتماع، ويمكن تعديل كل موعد لاحقاً قبل انعقاده.</p></div>}</>}
              <div className="grid gap-4 sm:grid-cols-3">
                <label><span className="mb-1.5 block text-q-caption font-bold text-q-text-2">التاريخ *</span><input required type="date" name="scheduled_date" className="h-11 w-full rounded-q-control border border-q-border px-3 text-q-ui outline-none focus:border-q-primary" /></label>
              </div>
              <div className="grid gap-4 sm:grid-cols-2">
                <label><span className="mb-1.5 block text-q-caption font-bold text-q-text-2">نوع المكان</span><select name="location_type" defaultValue="onsite" className="h-11 w-full rounded-q-control border border-q-border bg-q-surface px-3 text-q-ui outline-none focus:border-q-primary"><option value="onsite">حضوري</option><option value="online">افتراضي</option><option value="hybrid">مختلط</option></select></label>
                <label><span className="mb-1.5 block text-q-caption font-bold text-q-text-2">تفاصيل المكان</span><input name="location_details" placeholder="مثال: قاعة A-201" className="h-11 w-full rounded-q-control border border-q-border px-3 text-q-ui outline-none focus:border-q-primary" /></label>
              </div>
            </div>
            <div className="flex justify-end gap-3 border-t border-q-border bg-q-surface-2 px-6 py-4">
              <Button variant="secondary" type="button" onClick={() => setCreateModal(false)} disabled={creating} className="h-10 rounded-q-control border px-4 font-bold ">إلغاء</Button>
              <Button variant="primary" type="submit" disabled={creating || meetingOptionsLoading || !(meetingOptions?.meeting_units?.length) || !(meetingOptions?.meeting_types?.length)} className="min-h-11 rounded-q-control px-5 font-bold disabled:opacity-60">{creating ? "جارٍ الإنشاء…" : "إنشاء الاجتماع"}</Button>
            </div>
          </form>
        </div>
      )}

      {editModal && selected && <MeetingScheduleDialog meeting={selected} onClose={() => setEditModal(false)} onSaved={(saved) => {
        setEditModal(false); setSelected(saved);
        void loadMeetings();
        setNotice({ kind: "success", text: "حُفظ موعد الجلسة ومكانها." });
      }}/>}
      {instructionTarget&&selected&&<AgendaInstructionsDialog title={instructionTarget.title} initialValue={instructionTarget.text} inserting={!instructionTarget.updatedAt} onClose={()=>setInstructionTarget(null)} onSave={async text=>{
       await rpc("save_agenda_topic_instructions",{p_meeting_id:selected.id,p_topic_id:instructionTarget.topicId,p_instructions:text,p_expected_updated_at:instructionTarget.updatedAt??null});
       await openDetail(selected.id);setNotice({kind:"success",text:"حُفظت تعليمات هذا الموضوع في الاجتماع دون تغيير التصنيف."});
      }}/>}
    </div>
  );
}
