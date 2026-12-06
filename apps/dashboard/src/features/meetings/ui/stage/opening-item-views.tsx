"use client";

import { useState } from "react";
import { FileText, Upload } from "lucide-react";
import { InstructionContent } from "@/shared/content/instruction-content";
import { Badge } from "@/shared/ui/badge";
import { Button } from "@/shared/ui/button";
import { FilePicker } from "@/shared/ui/file-picker";
import { InlineMessage } from "@/shared/ui/inline-message";
import type { OpeningAgendaEntry, OpeningDecision, OpeningItemView, OpeningMinutes, OpeningTask } from "../../model/agenda-structure";

const dateFormat = new Intl.DateTimeFormat("ar-SA-u-ca-gregory-nu-latn", { day: "numeric", month: "long", year: "numeric" });
function formatDate(value: string | null | undefined) {
  if (!value) return null;
  const date = new Date(value.length <= 10 ? `${value}T00:00:00` : value);
  return Number.isNaN(date.getTime()) ? null : dateFormat.format(date);
}
function formatSize(bytes: number) {
  return bytes >= 1_048_576 ? `${(bytes / 1_048_576).toLocaleString("ar-SA-u-nu-latn", { maximumFractionDigits: 1 })} ميجابايت` : `${Math.max(1, Math.round(bytes / 1024)).toLocaleString("ar-SA-u-nu-latn")} كيلوبايت`;
}

/** The whole agenda, grouped by the domain each topic belongs to, in the order the council will take it. */
export function AgendaApprovalView({ agenda }: { agenda: OpeningAgendaEntry[] }) {
  if (agenda.length === 0) return <InlineMessage tone="warning">لا توجد بنود في جدول أعمال هذا الاجتماع.</InlineMessage>;
  const groups: Array<{ name: string; entries: OpeningAgendaEntry[] }> = [];
  for (const entry of agenda) {
    const name = entry.domain_name_ar ?? "بنود أخرى";
    const last = groups[groups.length - 1];
    if (last && last.name === name) last.entries.push(entry);
    else groups.push({ name, entries: [entry] });
  }
  return <div className="grid gap-5" aria-label="جدول أعمال الاجتماع">
    {groups.map((group) => <section key={`${group.name}-${group.entries[0].agenda_item_id}`} className="grid gap-2">
      <h4 className="m-0 border-b border-q-border pb-2 text-q-ui font-bold text-q-text-2">{group.name}</h4>
      <ol className="m-0 grid list-none gap-1 p-0">
        {group.entries.map((entry) => <li key={entry.agenda_item_id} className="flex items-start gap-3 rounded-q-control px-2 py-2">
          <span className="grid h-8 w-8 shrink-0 place-items-center rounded-full bg-q-surface-2 text-q-ui font-bold tabular-nums text-q-text">{entry.agenda_order}</span>
          <span className="min-w-0 grow text-q-body font-semibold text-q-text">{entry.title_ar}</span>
          {entry.topic_no && <span dir="ltr" className="shrink-0 pt-1 text-q-caption tabular-nums text-q-text-3">{entry.topic_no}</span>}
        </li>)}
      </ol>
    </section>)}
  </div>;
}

function MinutesText({ minutes }: { minutes: OpeningMinutes }) {
  const approved = formatDate(minutes.approved_at);
  return <article className="rounded-q-control border border-q-border bg-q-bg">
    <div className="border-b border-q-border px-5 py-3 text-q-caption font-bold text-q-text-2">{approved ? `نص المحضر المعتمد في ${approved}` : "نص المحضر المعتمد"}</div>
    <div className="q-reading p-5 text-q-body text-q-text sm:p-7"><InstructionContent value={minutes.text} /></div>
  </article>;
}

function UploadedMinutes({ meetingId, document }: { meetingId: string; document: NonNullable<OpeningItemView["document"]> }) {
  const url = `/api/admin/meetings/${encodeURIComponent(meetingId)}/opening/previous-minutes`;
  const previewable = document.mime_type === "application/pdf" || document.mime_type.startsWith("image/");
  return <article className="grid gap-3 rounded-q-control border border-q-border bg-q-bg p-4">
    <div className="flex flex-wrap items-center gap-3">
      <FileText size={22} className="text-q-link" aria-hidden="true" />
      <div className="min-w-0 grow">
        <p className="m-0 break-all text-q-ui font-bold text-q-text">{document.file_name}</p>
        <p className="m-0 text-q-caption text-q-text-2">{formatSize(document.file_size_bytes)}{formatDate(document.created_at) ? ` · رُفع في ${formatDate(document.created_at)}` : ""}</p>
      </div>
      <a href={url} className="inline-flex min-h-11 items-center rounded-q-control border border-q-primary px-4 text-q-ui font-bold text-q-link hover:bg-q-surface-2">تنزيل الملف</a>
    </div>
    {previewable && (document.mime_type === "application/pdf"
      ? <iframe title={`معاينة ${document.file_name}`} src={`${url}?disposition=inline`} className="h-[min(70dvh,40rem)] w-full rounded-q-control border border-q-border bg-q-surface" />
      // eslint-disable-next-line @next/next/no-img-element -- a private, authenticated file: next/image cannot fetch it
      : <img alt={`معاينة ${document.file_name}`} src={`${url}?disposition=inline`} className="max-h-[70dvh] w-full rounded-q-control border border-q-border bg-q-surface object-contain" />)}
    {!previewable && <p className="m-0 text-q-caption text-q-text-2">ملف Word لا يُعاين داخل الغرفة؛ نزّله لقراءته.</p>}
  </article>;
}

function UploadMinutes({ meetingId, replacing, onChanged }: { meetingId: string; replacing: boolean; onChanged: () => void }) {
  const [file, setFile] = useState<File | null>(null);
  const [state, setState] = useState<{ pending: boolean; error: string | null }>({ pending: false, error: null });
  async function submit() {
    if (!file || state.pending) return;
    setState({ pending: true, error: null });
    try {
      const form = new FormData();
      form.set("file", file);
      const response = await fetch(`/api/admin/meetings/${encodeURIComponent(meetingId)}/opening/previous-minutes`, { method: "POST", body: form });
      if (!response.ok) {
        const payload = await response.json().catch(() => null) as { error?: { message?: string } } | null;
        throw new Error(payload?.error?.message ?? "تعذر رفع المحضر. أعد المحاولة.");
      }
      setFile(null);
      setState({ pending: false, error: null });
      onChanged();
    } catch (error) {
      setState({ pending: false, error: error instanceof Error && /[؀-ۿ]/.test(error.message) ? error.message : "تعذر رفع المحضر. أعد المحاولة." });
    }
  }
  return <div className="grid gap-3 rounded-q-control border border-dashed border-q-border-strong p-4">
    <FilePicker label={replacing ? "استبدال ملف المحضر السابق" : "رفع المحضر السابق"} accept=".pdf,.png,.jpg,.jpeg,.docx" chosen={file ? [file] : []} disabled={state.pending} onChange={(files) => { setFile(files[0] ?? null); setState({ pending: false, error: null }); }} hint="PDF أو صورة أو Word، بحد أقصى 25 ميجابايت. يُحفظ الملف مع الاجتماع ويُعرض للمجلس." />
    <div className="flex flex-wrap items-center gap-3">
      <Button variant="secondary" disabled={!file} pending={state.pending} pendingLabel="جارٍ رفع المحضر…" onClick={() => void submit()}><Upload size={16} aria-hidden="true" />رفع المحضر</Button>
      {!file && !state.pending && <span className="text-q-caption text-q-text-2">اختر الملف أولاً لتفعيل الرفع.</span>}
    </div>
    {state.error && <InlineMessage tone="error">{state.error}</InlineMessage>}
  </div>;
}

/** The previous meeting's minutes: from the system when approved there, otherwise the file the chair uploads. */
export function PreviousMinutesView({ meetingId, view, onChanged }: { meetingId: string; view: OpeningItemView; onChanged: () => void }) {
  const previous = view.previous_meeting;
  return <div className="grid gap-4">
    {previous
      ? <p className="m-0 text-q-ui text-q-text-2">اجتماع المجلس السابق: <strong className="text-q-text">{previous.title_ar}</strong> (رقم {previous.meeting_no}) بتاريخ {formatDate(previous.scheduled_date)}.</p>
      : <InlineMessage tone="info">لا يوجد اجتماع سابق منتهٍ لهذا المجلس في النظام.</InlineMessage>}
    {view.minutes
      ? <MinutesText minutes={view.minutes} />
      : view.document
        ? <UploadedMinutes meetingId={meetingId} document={view.document} />
        : previous && <InlineMessage tone="warning">محضر الاجتماع السابق غير معتمد في النظام. ارفع نسخته ليُعرض على المجلس ويُحفظ مع هذا الاجتماع.</InlineMessage>}
    {view.can_upload && <UploadMinutes meetingId={meetingId} replacing={Boolean(view.document)} onChanged={onChanged} />}
    {!view.minutes && !view.document && !view.can_upload && previous && <p className="m-0 text-q-caption text-q-text-2">رفع المحضر من اختصاص رئيس المجلس ومقرره.</p>}
  </div>;
}

const TASK_STATUS: Record<OpeningTask["status"], { label: string; tone: "neutral" | "info" | "success" | "warning" }> = {
  new: { label: "لم تبدأ", tone: "neutral" },
  in_progress: { label: "قيد التنفيذ", tone: "info" },
  submitted: { label: "بانتظار التحقق", tone: "info" },
  completed: { label: "منجزة", tone: "success" },
  closed: { label: "مغلقة", tone: "success" },
  overdue: { label: "متأخرة", tone: "warning" },
};

function TaskRow({ task }: { task: OpeningTask }) {
  const status = TASK_STATUS[task.status] ?? TASK_STATUS.new;
  const due = formatDate(task.due_date);
  return <li className="grid gap-2 rounded-q-control border border-q-border bg-q-surface p-3">
    <div className="flex flex-wrap items-center gap-2">
      <span className="min-w-0 grow basis-56 text-q-ui font-bold text-q-text">{task.title_ar}</span>
      <Badge tone={status.tone}>{status.label}</Badge>
      {task.overdue && task.status !== "overdue" && <Badge tone="warning">تجاوزت موعدها</Badge>}
    </div>
    <div className="flex flex-wrap items-center gap-x-4 gap-y-1 text-q-caption text-q-text-2">
      {task.assignee_ar && <span>المكلَّف: {task.assignee_ar}</span>}
      {due && <span>الموعد: {due}</span>}
      <span dir="ltr" className="tabular-nums text-q-text-3">{task.action_no}</span>
    </div>
    <div className="flex items-center gap-3">
      <div role="progressbar" aria-label={`إنجاز المهمة ${task.title_ar}`} aria-valuemin={0} aria-valuemax={100} aria-valuenow={task.progress_percent} className="h-2 min-w-0 grow overflow-hidden rounded-full bg-q-neutral-soft">
        <div className="h-full rounded-full bg-q-primary" style={{ width: `${Math.min(100, Math.max(0, task.progress_percent))}%` }} />
      </div>
      <span className="w-12 shrink-0 text-end text-q-caption font-bold tabular-nums text-q-text">{task.progress_percent}٪</span>
    </div>
  </li>;
}

function DecisionBlock({ decision }: { decision: OpeningDecision }) {
  return <section className="grid gap-3">
    <header className="grid gap-1">
      {decision.agenda_title_ar && <h4 className="m-0 text-q-ui font-bold text-q-text-2">{decision.agenda_title_ar}</h4>}
      <p className="q-reading m-0 text-q-body text-q-text">{decision.decision_text}</p>
      <span dir="ltr" className="text-q-caption tabular-nums text-q-text-3">{decision.decision_no}</span>
    </header>
    <ul className="m-0 grid list-none gap-2 p-0">{decision.tasks.map((task) => <TaskRow key={task.id} task={task} />)}</ul>
  </section>;
}

/** Last meeting's decisions with the level their tasks reached; its minutes stand in when no decision was given tasks. */
export function PreviousDecisionsView({ meetingId, view, onChanged }: { meetingId: string; view: OpeningItemView; onChanged: () => void }) {
  const decisions = view.decisions ?? [];
  const summary = view.summary;
  if (decisions.length === 0) {
    return <div className="grid gap-4">
      {view.previous_meeting
        ? <InlineMessage tone="info">لم تُسند مهام إلى قرارات الاجتماع السابق، فيُعرض محضره بدلاً منها.</InlineMessage>
        : <InlineMessage tone="info">لا توجد قرارات سابقة لهذا المجلس في النظام للمتابعة.</InlineMessage>}
      {view.fallback_minutes
        ? <MinutesText minutes={view.fallback_minutes} />
        : view.document
          ? <UploadedMinutes meetingId={meetingId} document={view.document} />
          : view.previous_meeting && <InlineMessage tone="warning">محضر الاجتماع السابق غير معتمد في النظام، فلا يوجد ما يُعرض. يُرفع من بند إقرار المحضر السابق.</InlineMessage>}
      <span hidden onClick={onChanged} />
    </div>;
  }
  const stats = summary ? [
    { label: "مهام", value: summary.total },
    { label: "منجزة", value: summary.completed },
    { label: "متأخرة", value: summary.overdue },
    { label: "متوسط الإنجاز", value: `${summary.average_progress}٪` },
  ] : [];
  return <div className="grid gap-5">
    {view.previous_meeting && <p className="m-0 text-q-ui text-q-text-2">قرارات اجتماع <strong className="text-q-text">{view.previous_meeting.title_ar}</strong> (رقم {view.previous_meeting.meeting_no}) بتاريخ {formatDate(view.previous_meeting.scheduled_date)}.</p>}
    {summary && <dl aria-label="ملخص تنفيذ القرارات السابقة" className="m-0 grid grid-cols-2 gap-px overflow-hidden rounded-q-control border border-q-border bg-q-border sm:grid-cols-4">
      {stats.map((stat) => <div key={stat.label} className="grid gap-0.5 bg-q-surface px-4 py-3">
        <dd className="m-0 text-q-h2 font-bold leading-tight tabular-nums text-q-text">{stat.value}</dd>
        <dt className="text-q-caption text-q-text-2">{stat.label}</dt>
      </div>)}
    </dl>}
    <div className="grid gap-6">{decisions.map((decision) => <DecisionBlock key={decision.decision_id} decision={decision} />)}</div>
  </div>;
}
