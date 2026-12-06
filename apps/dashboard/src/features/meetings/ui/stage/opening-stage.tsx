"use client";

import { useState, type ReactNode } from "react";
import { Check } from "lucide-react";
import { Badge } from "@/shared/ui/badge";
import { Button } from "@/shared/ui/button";
import { InlineMessage } from "@/shared/ui/inline-message";
import { TextArea } from "@/shared/ui/text-area";
import { cn } from "@/shared/lib/utils";
import { currentOpeningItem, type OpeningItem } from "../../model/agenda-structure";
import { useOpeningItem } from "../use-opening-item";
import { AgendaApprovalView, PreviousDecisionsView, PreviousMinutesView } from "./opening-item-views";

export type OpeningActivity = { pendingKey: string | null; error: string | null };

type Props = {
  meetingId: string;
  items: OpeningItem[];
  /** Chair or rapporteur of the council: the only ones who open and confirm. */
  canRun: boolean;
  activity: OpeningActivity;
  onOpen: (key: string) => void;
  onConfirm: (key: string, text: string) => void;
  /** The council table, kept in view beside the item. */
  aside?: ReactNode;
};

const STATUS_LABEL: Record<OpeningItem["status"], string> = { pending: "بانتظار الفتح", in_discussion: "قيد المناقشة", done: "أُقرّ" };
const OPEN_LABEL: Record<OpeningItem["key"], string> = {
  agenda_approval: "فتح مناقشة جدول الأعمال",
  previous_minutes_approval: "فتح مناقشة المحضر السابق",
  previous_decisions_follow_up: "فتح مناقشة متابعة القرارات",
};
const CONFIRM_LABEL: Record<OpeningItem["key"], string> = {
  agenda_approval: "إقرار جدول الأعمال",
  previous_minutes_approval: "إقرار المحضر السابق",
  previous_decisions_follow_up: "إقرار المتابعة",
};

/** The three opening items as a track: where the council is, what is done, and a way back to read a finished one. */
function Track({ items, shownKey, onShow }: { items: OpeningItem[]; shownKey: string; onShow: (key: string) => void }) {
  return <ol aria-label="بنود الافتتاح" className="m-0 grid list-none gap-2 p-0 md:grid-cols-3">
    {items.map((item) => {
      const shown = item.key === shownKey;
      const reachable = item.status !== "pending" || shown;
      return <li key={item.key}>
        <button type="button" disabled={!reachable} aria-current={shown ? "step" : undefined} onClick={() => onShow(item.key)}
          className={cn("flex min-h-11 w-full items-center gap-3 rounded-q-control border px-3 py-2 text-start font-sans",
            shown ? "border-q-primary bg-q-surface-2" : "border-q-border bg-q-surface", reachable ? "hover:bg-q-surface-2" : "cursor-default")}>
          <span className={cn("grid h-8 w-8 shrink-0 place-items-center rounded-full text-q-ui font-bold tabular-nums",
            item.status === "done" ? "bg-q-success text-q-on-success" : item.status === "in_discussion" ? "bg-q-live text-q-on-primary" : "bg-q-neutral-soft text-q-text-2")}>
            {item.status === "done" ? <Check size={16} aria-hidden="true" /> : item.order}
          </span>
          <span className="grid min-w-0 gap-0.5">
            <span className="text-q-ui font-bold text-q-text">{item.title_ar}</span>
            <span className="text-q-caption text-q-text-2">{STATUS_LABEL[item.status]}</span>
          </span>
        </button>
      </li>;
    })}
  </ol>;
}

function ResolutionPanel({ item, defaultText, canRun, activity, onConfirm }: { item: OpeningItem; defaultText: string; canRun: boolean; activity: OpeningActivity; onConfirm: (key: string, text: string) => void }) {
  const [editing, setEditing] = useState(false);
  const [draft, setDraft] = useState<string | null>(null);
  const text = draft ?? defaultText;
  const pending = activity.pendingKey === item.key;
  const tooShort = text.trim().length < 5;
  const tooLong = text.trim().length > 1000;
  const invalid = tooShort ? "اكتب صيغة الإقرار (خمسة أحرف على الأقل)." : tooLong ? "صيغة الإقرار أطول من 1000 حرف." : null;
  return <section aria-labelledby={`resolution-${item.key}`} className="grid gap-3 rounded-q-control border border-q-border bg-q-surface-2 p-4">
    <h4 id={`resolution-${item.key}`} className="m-0 text-q-ui font-bold text-q-text">صيغة الإقرار</h4>
    {editing && canRun
      ? <TextArea label="نص الإقرار" value={text} rows={4} disabled={pending} error={invalid} onChange={(event) => setDraft(event.target.value)} />
      : <p className="q-reading m-0 text-q-body text-q-text">{text}</p>}
    {canRun
      ? <div className="flex flex-wrap items-center gap-3">
        <Button variant="success" pending={pending} pendingLabel="جارٍ تسجيل الإقرار…" disabled={Boolean(invalid)} onClick={() => onConfirm(item.key, text.trim())}>{CONFIRM_LABEL[item.key]}</Button>
        {!pending && <Button variant="ghost" onClick={() => { if (editing) setDraft(null); setEditing(!editing); }}>{editing ? "العودة للصيغة الافتراضية" : "تعديل الصيغة"}</Button>}
        {invalid && !editing && <span className="text-q-caption text-q-text-2">{invalid}</span>}
      </div>
      : <p className="m-0 text-q-caption text-q-text-2">يُقرّ البند رئيس المجلس أو مقرره بعد عرضه.</p>}
    {activity.error && activity.pendingKey === null && <InlineMessage tone="error">{activity.error}</InlineMessage>}
  </section>;
}

export function OpeningStage({ meetingId, items, canRun, activity, onOpen, onConfirm, aside }: Props) {
  const ordered = [...items].sort((a, b) => a.order - b.order);
  const current = currentOpeningItem(ordered);
  const [picked, setPicked] = useState<string | null>(null);
  const [retry, setRetry] = useState(0);
  const shown = ordered.find((item) => item.key === picked) ?? current ?? ordered[ordered.length - 1];
  const version = ordered.map((item) => `${item.key}:${item.status}`).join("|");
  // A pending item shows nothing yet: its content is read once the chair opens it.
  const { view, error, loading } = useOpeningItem(meetingId, shown.status === "pending" ? null : shown.key, version, retry);
  const opening = activity.pendingKey === shown.key;

  return <div className="@container/room"><div className="grid min-h-0 gap-4 @3xl/room:grid-cols-[minmax(0,1fr)_minmax(20rem,32rem)]">
    <div className="grid min-w-0 content-start gap-4">
      <header className="grid gap-1">
        <h3 className="m-0 text-q-h2 font-bold text-q-text">أولاً: الافتتاح</h3>
        <p className="m-0 text-q-ui text-q-text-2">بنود إجرائية يقرّها المجلس قبل الشروع في جدول الأعمال.</p>
      </header>
      <Track items={ordered} shownKey={shown.key} onShow={setPicked} />
      <article aria-labelledby="opening-current-title" className="grid gap-4 rounded-q-control border border-q-border bg-q-surface p-4 sm:p-6">
        <div className="flex flex-wrap items-center gap-3">
          <h4 id="opening-current-title" className="m-0 grow text-q-h3 font-bold text-q-text">{shown.title_ar}</h4>
          <Badge tone={shown.status === "done" ? "success" : shown.status === "in_discussion" ? "live" : "neutral"}>{STATUS_LABEL[shown.status]}</Badge>
        </div>
        {shown.status === "pending" && <div className="grid gap-3">
          <p className="m-0 text-q-body text-q-text-2">{canRun ? "افتح المناقشة ليُعرض البند على أعضاء المجلس في شاشاتهم." : "ينتظر رئيس المجلس أو مقرره فتح مناقشة هذا البند."}</p>
          {canRun && <div className="flex flex-wrap items-center gap-3">
            <Button size="lg" pending={opening} pendingLabel="جارٍ فتح المناقشة…" disabled={Boolean(activity.pendingKey) && !opening || shown.key !== current?.key} onClick={() => onOpen(shown.key)}>{OPEN_LABEL[shown.key]}</Button>
            {shown.key !== current?.key && <span className="text-q-caption text-q-text-2">تُفتح البنود بترتيبها.</span>}
          </div>}
          {activity.error && !opening && <InlineMessage tone="error">{activity.error}</InlineMessage>}
        </div>}
        {shown.status !== "pending" && loading && <p role="status" className="m-0 text-q-ui text-q-text-2">جارٍ تحميل محتوى البند…</p>}
        {shown.status !== "pending" && error && <div className="grid gap-2"><InlineMessage tone="error">{error}</InlineMessage><div><Button variant="secondary" onClick={() => setRetry((n) => n + 1)}>إعادة المحاولة</Button></div></div>}
        {shown.status !== "pending" && view && <>
          {shown.key === "agenda_approval" && <AgendaApprovalView agenda={view.agenda ?? []} />}
          {shown.key === "previous_minutes_approval" && <PreviousMinutesView meetingId={meetingId} view={view} onChanged={() => setRetry((n) => n + 1)} />}
          {shown.key === "previous_decisions_follow_up" && <PreviousDecisionsView meetingId={meetingId} view={view} onChanged={() => setRetry((n) => n + 1)} />}
          {shown.status === "in_discussion" && <ResolutionPanel key={shown.key} item={shown} defaultText={view.default_resolution_text} canRun={canRun} activity={activity} onConfirm={onConfirm} />}
          {shown.status === "done" && <section className="grid gap-1 rounded-q-control bg-q-success-soft p-4">
            <h4 className="m-0 text-q-ui font-bold text-q-success">الصيغة المقرّة{shown.resolution_edited ? " (بعد تعديل الصيغة الافتراضية)" : ""}</h4>
            {shown.resolution_text ? <p className="q-reading m-0 text-q-body text-q-text">{shown.resolution_text}</p> : <p className="m-0 text-q-ui text-q-text-2">أُقرّ هذا البند قبل حفظ نص الإقرار.</p>}
            {shown.completed_by_name_ar && <p className="m-0 text-q-caption text-q-text-2">أقرّه: {shown.completed_by_name_ar}</p>}
          </section>}
        </>}
        {shown.status === "done" && !view && !loading && !error && null}
      </article>
    </div>
    {aside && <aside aria-label="طاولة المجلس" className="min-w-0">{aside}</aside>}
  </div></div>;
}
