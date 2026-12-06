"use client";
import { useEffect, useEffectEvent, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { CalendarDays, ChevronLeft, Clock, FileText, ListChecks, MapPin, Play, RefreshCw, Users } from "lucide-react";
import { meetingRpc } from "../api/meetings-client";
import { meetingJourney, type MeetingJourneyKey } from "../model/meeting-journey";
import { meetingStatusLabels, meetingStatusTone, type MeetingDetail, type MeetingReadiness, type MeetingStartTiming, type MeetingTopicAttachment } from "../model/meeting";
import { lateCycleMessage, meetingLocationLabel, meetingScheduleLabel, meetingTimeLabel } from "../model/meeting-schedule";
import { localDateKey } from "../model/meeting-operational-state";
import { InvitationStatus, InvitationTimingDialog } from "./invitation-timing-dialog";
import { MeetingStartConfirmationDialog } from "./meeting-start-confirmation-dialog";
import { MeetingPreparationConfirmationDialog } from "./meeting-preparation-confirmation-dialog";
import { MeetingAgendaPanel } from "./meeting-agenda-panel";
import { useAgendaStructure } from "./use-agenda-structure";
import { Badge } from "@/shared/ui/badge";
import { MeetingMinutesDownloadButton } from "./meeting-minutes-download-button";
import { Button } from "@/shared/ui/button";
import { Card } from "@/shared/ui/card";
import { InlineMessage } from "@/shared/ui/inline-message";
import { Dialog } from "@/shared/ui/dialog";
import { TextArea } from "@/shared/ui/text-area";
import { JourneyRail } from "@/shared/ui/journey-rail";

export function MeetingDetailsJourney({ meetingId }: { meetingId: string }) {
  const router = useRouter();
  const [meeting, setMeeting] = useState<MeetingDetail | null>(null);
  const [readiness, setReadiness] = useState<MeetingReadiness | null>(null);
  const [attachments, setAttachments] = useState<MeetingTopicAttachment[]>([]);
  const [attachmentError, setAttachmentError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [success, setSuccess] = useState<string | null>(null);
  const [invitationOpen, setInvitationOpen] = useState(false);
  const [startTiming, setStartTiming] = useState<MeetingStartTiming | null>(null);
  const [preparationConfirmationOpen, setPreparationConfirmationOpen] = useState(false);
  const [reactivationOpen, setReactivationOpen] = useState(false);
  const [reactivationReason, setReactivationReason] = useState("");
  const [reactivationError, setReactivationError] = useState<string | null>(null);
  const [selectedStageKey, setSelectedStageKey] = useState<MeetingJourneyKey | null>(null);
  const agendaStructure = useAgendaStructure(meeting?.id, meeting?.updated_at);

  async function load() {
    setLoading(true); setError(null);
    setAttachmentError(null);
    try {
      const detail = await meetingRpc<MeetingDetail>("get_meeting_detail", { p_meeting_id: meetingId }, { timeoutMs: 12_000 });
      setMeeting(detail);
      setSelectedStageKey(meetingJourney(detail.status).find((step) => step.state === "current")?.key ?? "setup");
      const shouldReadReadiness = ["draft", "scheduled", "ready_to_start"].includes(detail.status) && detail.cycle_available !== false;
      const [attachmentResult, readinessResult] = await Promise.allSettled([
        detail.agenda_items?.length
          ? meetingRpc<MeetingTopicAttachment[]>("list_meeting_topic_attachments", { p_meeting_id: meetingId }, { timeoutMs: 12_000 })
          : Promise.resolve([]),
        // A meeting ahead of its cycle cannot be prepared, so its readiness is not asked for.
        shouldReadReadiness
          ? meetingRpc<MeetingReadiness>("get_meeting_readiness", { p_meeting_id: meetingId }, { timeoutMs: 12_000 })
          : Promise.resolve(null),
      ]);
      if (attachmentResult.status === "fulfilled") {
        setAttachments(Array.isArray(attachmentResult.value) ? attachmentResult.value : []);
      } else {
        setAttachments([]);
        setAttachmentError("تعذر تحميل مرفقات جدول الأعمال. أعد تحميل الصفحة للمحاولة مرة أخرى.");
      }
      if (readinessResult.status === "fulfilled") setReadiness(readinessResult.value);
      else {
        setReadiness(null);
        const cause = readinessResult.reason;
        setError(cause instanceof Error ? `تعذر فحص جاهزية الاجتماع: ${cause.message}` : "تعذر فحص جاهزية الاجتماع.");
      }
    } catch (cause) { setError(cause instanceof Error ? cause.message : "تعذر تحميل تفاصيل الاجتماع."); }
    finally { setLoading(false); }
  }

  const loadMeeting = useEffectEvent(load);
  useEffect(() => {
    const timer = window.setTimeout(() => void loadMeeting(), 0);
    return () => window.clearTimeout(timer);
  }, [meetingId]);

  async function transition(toStatus: string) {
    if (!meeting) return false;
    setBusy(true); setError(null);
    try {
      await meetingRpc("transition_meeting", { p_meeting_id: meeting.id, p_to_status: toStatus, p_reason: null, p_expected_updated_at: meeting.updated_at ?? null });
      await load();
      return true;
    } catch (cause) { setError(cause instanceof Error ? cause.message : "تعذر تنفيذ الخطوة التالية."); return false; }
    finally { setBusy(false); }
  }

  async function reactivateCancelledMeeting() {
    if (!meeting?.updated_at || busy) return;
    const reason = reactivationReason.trim();
    if (reason.length < 5) { setReactivationError(meeting.status === "postponed" ? "اكتب سبب إعادة استكمال الاجتماع (5 أحرف على الأقل)." : "اكتب سبب إعادة تفعيل الاجتماع (5 أحرف على الأقل)."); return; }
    setBusy(true); setReactivationError(null); setError(null); setSuccess(null);
    try {
      const resuming = meeting.status === "postponed";
      await meetingRpc(resuming ? "resume_postponed_meeting_v2" : "reactivate_cancelled_meeting_with_reason_v2", {
        p_meeting_id: meeting.id,
        p_reason: reason,
        p_expected_updated_at: meeting.updated_at,
      });
      setReactivationOpen(false); setReactivationReason("");
      await load();
      setSuccess(resuming ? "أُعيد استكمال الاجتماع من خطوة ما قبل التأجيل؛ قرار النصاب ينتظر رئيس المجلس." : "تمت إعادة تفعيل الاجتماع نفسه، ولم يُنشأ اجتماع بديل.");
    } catch (cause) {
      setReactivationError(cause instanceof Error ? cause.message : meeting.status === "postponed" ? "تعذر إعادة استكمال الاجتماع." : "تعذر إعادة تفعيل الاجتماع.");
    } finally { setBusy(false); }
  }

  async function startSession(confirmedOffSchedule: boolean) {
    if (!meeting) return;
    setBusy(true); setError(null);
    try {
      if (!confirmedOffSchedule) {
        const timing = await meetingRpc<MeetingStartTiming>("get_meeting_session_start_timing_v2", { p_meeting_id: meeting.id });
        if (timing.requires_confirmation) { setStartTiming(timing); return; }
      }
      await meetingRpc("open_meeting_session", { p_meeting_id: meeting.id, p_expected_updated_at: meeting.updated_at, p_confirmed_off_schedule: confirmedOffSchedule });
      router.push(`/admin/meetings/${meeting.id}/live`);
    } catch (cause) { setError(cause instanceof Error ? cause.message : "تعذر فتح الجلسة."); }
    finally { setBusy(false); }
  }

  // Only the first load replaces the page. A refresh after an action keeps the
  // page and any open dialog, so a confirmation stays on screen and an action
  // cannot be repeated by mistake.
  if (loading && !meeting) return <Card aria-busy="true" className="grid min-h-72 place-items-center"><p className="text-q-ui text-q-text-2">جارٍ تحميل رحلة الاجتماع…</p></Card>;
  if (!meeting) return <Card><InlineMessage tone="error">{error ?? "تعذر تحميل تفاصيل الاجتماع."}</InlineMessage><Button className="mt-4" variant="secondary" onClick={() => void load()}><RefreshCw size={17}/>إعادة المحاولة</Button></Card>;

  const journey = meetingJourney(meeting.status);
  const current = journey.find((step) => step.state === "current")!;
  const selectedIndex = Math.max(0, journey.findIndex((step) => step.key === selectedStageKey));
  const selected = journey[selectedIndex] ?? current;
  const viewingCurrent = selected.key === current.key;
  const unmet = readiness?.checks.filter((check) => !check.complete) ?? [];
  const ready = readiness?.ready !== false;
  const canViewInvitationDelivery = meeting.capabilities?.can_view_invitation_delivery === true;
  const invitationPrepared = canViewInvitationDelivery && meeting.invitation_summary?.prepared === true;
  const hasSecondaryActions = Boolean(
    meeting.capabilities?.can_manage
      || meeting.capabilities?.can_cancel
      || meeting.capabilities?.can_archive
      || meeting.capabilities?.can_manage_agenda
      || (meeting.status === "scheduled" && meeting.capabilities?.can_prepare_session),
  );

  const primary = (() => {
    if (meeting.status === "postponed") return meeting.capabilities?.can_resume_postponed
      ? <Button onClick={() => { setReactivationError(null); setReactivationOpen(true); }}><Play size={18}/>إعادة استكمال الاجتماع</Button>
      : meeting.capabilities?.resume_postponed_block ? <span className="flex flex-col gap-1"><Button disabled><Play size={18}/>إعادة استكمال الاجتماع</Button><small className="text-q-caption text-q-text-2">{meeting.capabilities.resume_postponed_block}</small></span> : null;
    if (meeting.status === "cancelled" && meeting.capabilities?.can_manage) return <Button onClick={() => { setReactivationError(null); setReactivationOpen(true); }}><RefreshCw size={18}/>إعادة تفعيل الاجتماع</Button>;
    // Before its cycle opens a plan meeting is for viewing only; the reason sits beside the action.
    if (meeting.cycle_available === false && ["draft", "scheduled"].includes(meeting.status)) return <span className="flex flex-col gap-1"><Button disabled><ListChecks size={18}/>استكمال الإعداد وجدول الأعمال</Button><span className="text-q-caption text-q-text-2">{meeting.cycle_unavailable_reason}</span></span>;
    if (meeting.status === "draft") return <Link href={`/admin/meetings?manage=${meeting.id}`} className="inline-flex min-h-11 items-center gap-2 rounded-q-control bg-q-primary px-5 text-q-ui font-bold text-q-on-primary"><ListChecks size={18}/>استكمال الإعداد وجدول الأعمال</Link>;
    if (meeting.status === "scheduled" && meeting.capabilities?.can_send_invitations) return <Button variant={invitationPrepared ? "secondary" : "primary"} disabled={!ready} onClick={() => setInvitationOpen(true)}><Users size={18}/>{invitationPrepared ? "عرض الدعوة المجهزة" : "معاينة الدعوة وتجهيزها"}</Button>;
    if (meeting.status === "ready_to_start" && meeting.capabilities?.can_start_session) return <Button variant="success" pending={busy} pendingLabel="جارٍ التحقق من الموعد…" onClick={() => void startSession(false)}><Play size={18}/>فتح الجلسة</Button>;
    if (meeting.status === "in_progress") return <Link href={`/admin/meetings/${meeting.id}/live`} className="inline-flex min-h-11 items-center gap-2 rounded-q-control bg-q-success px-5 text-q-ui font-bold text-q-on-success"><Play size={18}/>متابعة الجلسة الحية</Link>;
    if (["waiting_for_minutes", "waiting_for_approval"].includes(meeting.status)) return <Link href={`/admin/meetings/${meeting.id}/minutes`} className="inline-flex min-h-11 items-center gap-2 rounded-q-control bg-q-primary px-5 text-q-ui font-bold text-q-on-primary"><FileText size={18}/>فتح المحضر والمصادقات</Link>;
    if (["closed", "archived"].includes(meeting.status)) return <Link href="/admin/follow-up" className="inline-flex min-h-11 items-center gap-2 rounded-q-control bg-q-primary px-5 text-q-ui font-bold text-q-on-primary"><ListChecks size={18}/>متابعة القرارات والتكليفات</Link>;
    return null;
  })();

  return <div className="space-y-5" aria-busy={loading}>
    <Card className="space-y-5">
      <div className="flex flex-wrap items-start justify-between gap-4"><div><div className="flex flex-wrap items-center gap-2"><Badge tone={meetingStatusTone[meeting.status] ?? "info"}>{meetingStatusLabels[meeting.status] ?? "حالة الاجتماع"}</Badge>{meeting.meeting_kind === "extraordinary" && <Badge tone="info">اجتماع استثنائي</Badge>}<span className="text-q-caption text-q-text-2">{meeting.meeting_no ?? "اجتماع"}</span></div><h1 className="mt-3 text-q-h1 font-bold">{meeting.title_ar}</h1><p className="mt-2 text-q-ui text-q-text-2">{meeting.unit_name_ar ?? meeting.governance_unit_name_ar ?? "المجلس"}</p></div><Link href="/admin/meetings" className="inline-flex min-h-11 items-center gap-2 rounded-q-control border border-q-border px-4 text-q-ui font-bold text-q-link"><ChevronLeft size={18}/>كل الاجتماعات</Link></div>
      <div className="overflow-x-auto pb-2">
        <JourneyRail
          className="min-w-[36rem]"
          label="رحلة الاجتماع"
          selectedIndex={selectedIndex}
          onSelect={(index) => { if (journey[index]?.state !== "locked") setSelectedStageKey(journey[index].key); }}
          steps={journey.map((step) => ({ label: step.label, detail: step.description, state: step.state === "locked" ? "upcoming" : step.state }))}
        />
      </div>
      {journey.some((step) => step.state === "locked") && <p className="text-q-caption text-q-text-2">تُفتح المراحل اللاحقة بعد إكمال {current.label}.</p>}
    </Card>

    {error && <InlineMessage tone="error">{error}</InlineMessage>}
    {success && <InlineMessage tone="success">{success}</InlineMessage>}
    {meeting.cycle_available === false && meeting.cycle_unavailable_reason && <InlineMessage tone="warning">{meeting.cycle_unavailable_reason}</InlineMessage>}
    {lateCycleMessage(meeting, localDateKey()) && <InlineMessage tone="warning">{lateCycleMessage(meeting, localDateKey())}{meeting.capabilities?.can_manage && <> <Link href={`/admin/meetings?manage=${meeting.id}`} className="font-bold text-q-link underline">تحديد الموعد الجديد</Link></>}</InlineMessage>}
    <div className="grid gap-5 lg:grid-cols-[minmax(0,1.5fr)_minmax(18rem,.7fr)]">
      <Card live={meeting.status === "in_progress"}>
        <h2 className="mt-1 text-q-h2 font-bold">{selected.label}</h2>
<p className="text-q-caption font-bold text-q-text-2">{viewingCurrent ? "المرحلة الحالية" : "مرحلة مكتملة للقراءة"}</p><p className="mt-2 text-q-ui leading-7 text-q-text-2">{selected.description}</p>
        {meeting.schedule_exception_reason && <InlineMessage tone="warning" className="mt-4"><strong>منعقد خارج موعد الدورة.</strong> السبب: {meeting.schedule_exception_reason}</InlineMessage>}
        <div className="mt-5 grid gap-3 sm:grid-cols-2"><Fact icon={CalendarDays} label="الموعد" value={meetingScheduleLabel(meeting)}/><Fact icon={Clock} label="الوقت" value={meetingTimeLabel(meeting)}/><Fact icon={MapPin} label="المكان" value={meetingLocationLabel(meeting)}/><Fact icon={ListChecks} label="جدول الأعمال" value={`${meeting.agenda_items?.length ?? 0} بند`}/></div>
        <StageReadingSummary stage={selected.key} meeting={meeting} viewingCurrent={viewingCurrent}/>
        {viewingCurrent && selected.key === "invitation" && canViewInvitationDelivery && meeting.invitation_summary?.prepared && <InvitationStatus summary={meeting.invitation_summary} className="mt-4"/>}
        {viewingCurrent && <div className="mt-6 border-t border-q-border pt-5"><div className="flex flex-wrap items-center gap-3">{primary}{meeting.capabilities?.can_manage_agenda && ["draft", "scheduled"].includes(meeting.status) && <Link href={`/admin/meetings?manage=${meeting.id}`} className="inline-flex min-h-11 items-center gap-2 rounded-q-control border border-q-primary bg-q-surface px-5 text-q-ui font-bold text-q-link hover:bg-q-surface-2"><ListChecks size={18}/>إدارة جدول الأعمال والتعليمات</Link>}{["closed", "archived"].includes(meeting.status) && <><Link href={`/admin/meetings/${meeting.id}/minutes`} className="inline-flex min-h-11 items-center gap-2 rounded-q-control border border-q-primary bg-q-surface px-5 text-q-ui font-bold text-q-link hover:bg-q-surface-2"><FileText size={18}/>عرض المحضر المعتمد</Link><MeetingMinutesDownloadButton meetingId={meeting.id} meetingTitle={meeting.title_ar}/></>}{hasSecondaryActions && <details><summary className="flex min-h-11 cursor-pointer items-center rounded-q-control border border-q-border px-4 text-q-ui font-bold text-q-link">إجراءات أخرى</summary><div className="mt-2 grid gap-2 rounded-q-card border border-q-border bg-q-surface p-3">{meeting.status === "scheduled" && meeting.capabilities?.can_prepare_session && <Button variant="secondary" disabled={!ready || busy} onClick={() => setPreparationConfirmationOpen(true)}>اعتماد جدول الأعمال وتجهيز الاجتماع للبدء</Button>}{(meeting.capabilities?.can_manage || meeting.capabilities?.can_cancel || meeting.capabilities?.can_archive) && <Link href={`/admin/meetings?manage=${meeting.id}`} className="inline-flex min-h-11 items-center justify-center rounded-q-control border border-q-border px-4 text-q-ui font-bold text-q-link">تعديل الموعد أو الإلغاء أو الأرشفة</Link>}</div></details>}</div>{!primary && <p className="text-q-ui text-q-text-2">لا يوجد إجراء مطلوب منك في هذه المرحلة.</p>}{!ready && unmet.length > 0 && <p className="mt-3 text-q-caption text-q-warning">قبل المتابعة: {unmet.map((check) => check.label).join("، ")}.</p>}</div>}
      </Card>
      <Card className="p-0">
        <MeetingAgendaPanel
          meetingId={meeting.id}
          items={meeting.agenda_items ?? []}
          structure={agendaStructure}
          attachments={attachments}
          editable={false}
          busy={false}
          eligibleCount={null}
          onAddProposals={() => undefined}
          onMove={() => undefined}
          onRemove={() => undefined}
        />
        {attachmentError && <InlineMessage tone="error" className="mx-4 mb-4">{attachmentError}</InlineMessage>}
      </Card>
    </div>
    {invitationOpen && meeting.updated_at && meeting.capabilities?.can_send_invitations && <InvitationTimingDialog meetingId={meeting.id} expectedUpdatedAt={meeting.updated_at} startTime={meeting.start_time} endTime={meeting.end_time} invitationSummary={canViewInvitationDelivery ? meeting.invitation_summary : undefined} onClose={() => setInvitationOpen(false)} onSent={() => void load()}/>}
    {startTiming && <MeetingStartConfirmationDialog timing={startTiming} pending={busy} error={error} onClose={() => setStartTiming(null)} onConfirm={() => void startSession(true)}/>}
    {reactivationOpen && <Dialog title={meeting.status === "postponed" ? "إعادة استكمال الاجتماع" : "إعادة تفعيل الاجتماع"} description={meeting.status === "postponed" ? "يعود الاجتماع المؤجل نفسه إلى الجلسة الجارية بحضوره ونصابه، ويبقى قرار النصاب بانتظار رئيس المجلس. يُحفظ السبب في سجله وسجل التدقيق." : "يعود الاجتماع الملغى نفسه دون إنشاء اجتماع بديل، ويُحفظ السبب في سجله وسجل التدقيق."} onClose={() => { if (!busy) setReactivationOpen(false); }} closeDisabled={busy}
      footer={<>
        {reactivationError && <InlineMessage tone="error" className="w-full">{reactivationError}</InlineMessage>}
        <Button variant="secondary" disabled={busy} onClick={() => setReactivationOpen(false)}>إلغاء</Button>
        <Button pending={busy} pendingLabel={meeting.status === "postponed" ? "جارٍ إعادة الاستكمال…" : "جارٍ إعادة التفعيل…"} onClick={() => void reactivateCancelledMeeting()}>{meeting.status === "postponed" ? "إعادة الاستكمال" : "إعادة التفعيل"}</Button>
      </>}>
      <TextArea label={meeting.status === "postponed" ? "سبب إعادة الاستكمال" : "سبب إعادة التفعيل"} value={reactivationReason} onChange={(event) => { setReactivationReason(event.target.value); setReactivationError(null); }} maxLength={1000} rows={3}/>
    </Dialog>}
    {preparationConfirmationOpen && <MeetingPreparationConfirmationDialog pending={busy} error={error} onClose={() => { if (!busy) { setPreparationConfirmationOpen(false); setError(null); } }} onConfirm={() => void (async () => { if (await transition("ready_to_start")) setPreparationConfirmationOpen(false); })()}/>}
  </div>;
}

function StageReadingSummary({ stage, meeting, viewingCurrent }: { stage: MeetingJourneyKey; meeting: MeetingDetail; viewingCurrent: boolean }) {
  const finished = !viewingCurrent;
  const itemCount = meeting.agenda_items?.length ?? 0;
  const labels: Record<MeetingJourneyKey, string> = {
    setup: `${itemCount} بند في جدول الأعمال، وبيانات الموعد والمكان مثبتة أعلاه.`,
    invitation: finished ? "انتهت مرحلة الدعوة وانتقل الاجتماع إلى المرحلة التالية." : "راجع بيانات الموعد والمدعوين قبل تجهيز الدعوة.",
    session: finished ? `انتهت الجلسة بعد معالجة ${itemCount} بند.` : "تُدار الحضور والمناقشة والتصويت من الغرفة الحية.",
    minutes: finished ? "اكتملت مرحلة المحضر والمصادقات، ويمكن الرجوع إلى سجلها." : "يُعد المحضر وتُجمع المصادقات والتواقيع في هذه المرحلة.",
    follow_up: "تعرض المتابعة القرارات والتكليفات الناتجة عن الاجتماع بعد اعتماد المحضر.",
  };
  return <div className="mt-5 rounded-q-control bg-q-surface-2 p-4"><p className="text-q-ui leading-7 text-q-text-2">{labels[stage]}</p>{stage === "minutes" && <Link href={`/admin/meetings/${meeting.id}/minutes`} className="mt-3 inline-flex min-h-11 items-center gap-2 text-q-ui font-bold text-q-link"><FileText size={18}/>عرض سجل المحضر والمصادقات</Link>}{stage === "session" && meeting.status === "in_progress" && <Link href={`/admin/meetings/${meeting.id}/live`} className="mt-3 inline-flex min-h-11 items-center gap-2 text-q-ui font-bold text-q-link"><Play size={18}/>فتح الغرفة الحية</Link>}</div>;
}

function Fact({ icon: Icon, label, value }: { icon: typeof CalendarDays; label: string; value: string }) {
  return <div className="flex items-start gap-3 rounded-q-control bg-q-surface-2 p-3"><Icon className="mt-0.5 shrink-0 text-q-link" size={19}/><div><p className="text-q-caption text-q-text-2">{label}</p><p className="mt-1 text-q-ui font-bold text-q-text">{value}</p></div></div>;
}
