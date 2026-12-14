"use client";

import { useState, type ReactNode } from "react";
import { BadgeCheck, Check, ClipboardCheck, FileText, ListChecks, Play, Plus, Stamp } from "lucide-react";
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
  /** Adds a topic to the agenda while it is being approved. */
  onAddTopic?: () => void;
  /** Changes when a topic was added, so the agenda shown is read again. */
  topicsVersion?: number;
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

const ITEM_ICON = { agenda_approval: ListChecks, previous_minutes_approval: FileText, previous_decisions_follow_up: ClipboardCheck } as const;
const WILL_SHOW: Record<OpeningItem["key"], string[]> = {
  agenda_approval: ["جدول الأعمال كاملاً مجمّعاً بالمحاور", "ترتيب البنود وأرقامها", "صيغة الإقرار لتؤكدها أو تعدّلها"],
  previous_minutes_approval: ["محضر اجتماع المجلس السابق", "نصه المعتمد في النظام أو الملف المرفوع", "صيغة الإقرار لتؤكدها أو تعدّلها"],
  previous_decisions_follow_up: ["قرارات الاجتماع السابق ومهامها", "مستوى تنفيذ كل مهمة وموعدها", "صيغة الإحاطة لتؤكدها أو تعدّلها"],
};
const FEMININE_ORDINAL = ["الأول", "الثاني", "الثالث"];

/** The three opening items as one path: done behind, the current one lit, the rest ahead. A finished item can be read again. */
function Stepper({ items, shownKey, onShow }: { items: OpeningItem[]; shownKey: string; onShow: (key: string) => void }) {
  return <ol aria-label="بنود الافتتاح" className="m-0 grid list-none grid-cols-3 gap-2 p-0">
    {items.map((item, index) => {
      const shown = item.key === shownKey;
      const reachable = item.status !== "pending" || shown;
      const done = item.status === "done";
      const live = item.status === "in_discussion";
      return <li key={item.key} className="relative min-w-0">
        {index > 0 && <span aria-hidden="true" className={cn("absolute end-1/2 top-6 h-0.5 w-full -translate-y-1/2 bg-q-on-stage", items[index - 1]?.status !== "done" && "opacity-30")} />}
        <button type="button" disabled={!reachable} aria-current={shown ? "step" : undefined} onClick={() => onShow(item.key)}
          className={cn("relative grid w-full justify-items-center gap-2 rounded-q-control px-1 py-1 font-sans text-center", reachable ? "cursor-pointer" : "cursor-default",
            "focus-visible:outline focus-visible:outline-3 focus-visible:outline-q-on-stage")}>
          <span className={cn("grid h-10 w-10 place-items-center rounded-full border-2 text-q-ui font-bold tabular-nums transition-colors",
            done ? "border-q-success bg-q-success text-q-on-success" : live ? "q-seat-waiting border-q-live bg-q-live text-q-on-primary" : shown ? "border-q-on-stage bg-q-surface text-q-text" : "border-q-on-stage bg-transparent text-q-on-stage opacity-60")}>
            {done ? <Check size={18} aria-hidden="true" /> : item.order}
          </span>
          <span className={cn("text-q-caption font-bold leading-snug text-q-on-stage", !shown && "opacity-75")}>{item.title_ar}</span>
          <span className="text-q-caption text-q-on-stage opacity-80">{STATUS_LABEL[item.status]}</span>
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
  return <section aria-labelledby={`resolution-${item.key}`} className="grid gap-4 rounded-q-card border border-q-border border-s-4 border-s-q-success bg-q-surface p-5 shadow-sm">
    <div className="flex items-center gap-3">
      <span className="grid h-10 w-10 shrink-0 place-items-center rounded-full bg-q-success-soft text-q-success"><Stamp size={20} aria-hidden="true" /></span>
      <h4 id={`resolution-${item.key}`} className="m-0 text-q-h3 font-bold text-q-text">صيغة الإقرار</h4>
    </div>
    {editing && canRun
      ? <TextArea label="نص الإقرار" value={text} rows={4} disabled={pending} error={invalid} onChange={(event) => setDraft(event.target.value)} />
      : <blockquote className="q-reading m-0 border-s-2 border-q-border ps-4 text-q-body text-q-text">{text}</blockquote>}
    {canRun
      ? <div className="flex flex-wrap items-center gap-3">
        <Button variant="success" size="lg" pending={pending} pendingLabel="جارٍ تسجيل الإقرار…" disabled={Boolean(invalid)} onClick={() => onConfirm(item.key, text.trim())}><Check size={18} aria-hidden="true" />{CONFIRM_LABEL[item.key]}</Button>
        {!pending && <Button variant="ghost" onClick={() => { if (editing) setDraft(null); setEditing(!editing); }}>{editing ? "العودة للصيغة الافتراضية" : "تعديل الصيغة"}</Button>}
        {invalid && !editing && <span className="text-q-caption text-q-text-2">{invalid}</span>}
      </div>
      : <div className="flex flex-wrap items-center gap-3">
        <Button variant="success" size="lg" disabled aria-describedby={`why-${item.key}`}><Check size={18} aria-hidden="true" />{CONFIRM_LABEL[item.key]}</Button>
        <span id={`why-${item.key}`} className="flex items-center gap-2 text-q-caption text-q-text-2"><span className="q-live-dot h-2 w-2 rounded-full bg-q-live" aria-hidden="true" />يُقرّ البند رئيس المجلس أو مقرره بعد عرضه.</span>
      </div>}
    {activity.error && activity.pendingKey === null && <InlineMessage tone="error">{activity.error}</InlineMessage>}
  </section>;
}

/** What waits behind «فتح مناقشة البند»: the item's icon, what the council will see, and the one button that starts it. */
function ReadyPanel({ item, canRun, current, activity, onOpen }: { item: OpeningItem; canRun: boolean; current: boolean; activity: OpeningActivity; onOpen: (key: string) => void }) {
  const Icon = ITEM_ICON[item.key];
  const opening = activity.pendingKey === item.key;
  return <div className="grid gap-5 sm:grid-cols-[auto_minmax(0,1fr)] sm:items-start">
    <span className="grid h-20 w-20 place-items-center rounded-full bg-q-surface-2 text-q-link" aria-hidden="true"><Icon size={36} /></span>
    <div className="grid gap-4">
      <div className="grid gap-2">
        <h4 className="m-0 text-q-ui font-bold text-q-text-2">ما سيُعرض على المجلس</h4>
        <ul className="m-0 grid list-none gap-2 p-0">{WILL_SHOW[item.key].map((line) => <li key={line} className="flex items-start gap-2 text-q-body text-q-text"><Check size={18} aria-hidden="true" className="mt-1 shrink-0 text-q-success" />{line}</li>)}</ul>
      </div>
      {canRun
        ? <div className="flex flex-wrap items-center gap-3">
          <Button size="lg" pending={opening} pendingLabel="جارٍ فتح المناقشة…" disabled={(Boolean(activity.pendingKey) && !opening) || !current} onClick={() => onOpen(item.key)}><Play size={18} aria-hidden="true" />{OPEN_LABEL[item.key]}</Button>
          {!current && <span className="text-q-caption text-q-text-2">تُفتح البنود بترتيبها.</span>}
        </div>
        : <div className="flex flex-wrap items-center gap-3">
          <Button size="lg" disabled aria-describedby={`why-open-${item.key}`}><Play size={18} aria-hidden="true" />{OPEN_LABEL[item.key]}</Button>
          <span id={`why-open-${item.key}`} className="flex items-center gap-2 text-q-ui text-q-text-2"><span className="q-live-dot h-2 w-2 rounded-full bg-q-live" aria-hidden="true" />ينتظر رئيس المجلس أو مقرره فتح مناقشة هذا البند.</span>
        </div>}
      {activity.error && !opening && <InlineMessage tone="error">{activity.error}</InlineMessage>}
    </div>
  </div>;
}

export function OpeningStage({ meetingId, items, canRun, activity, onOpen, onConfirm, onAddTopic, topicsVersion = 0, aside }: Props) {
  const list = [...items].sort((a, b) => a.order - b.order);
  const current = currentOpeningItem(list);
  const [picked, setPicked] = useState<string | null>(null);
  const [retry, setRetry] = useState(0);
  const shown = list.find((item) => item.key === picked) ?? current ?? list[list.length - 1];
  const version = list.map((item) => `${item.key}:${item.status}`).join("|") + `|t${topicsVersion}`;
  // A pending item shows nothing yet: its content is read once the chair opens it.
  const { view, error, loading } = useOpeningItem(meetingId, shown.status === "pending" ? null : shown.key, version, retry);
  const doneCount = list.filter((item) => item.status === "done").length;

  return <div className="@container/room">
    <div className="grid min-h-0 gap-4 @3xl/room:grid-cols-[minmax(0,1fr)_minmax(20rem,32rem)]">
      <div className="grid min-w-0 content-start gap-4">
        <header className="q-stage grid gap-5 rounded-q-card p-5 sm:p-6">
          <div className="flex flex-wrap items-end justify-between gap-3">
            <div className="grid gap-1">
              <h3 className="m-0 text-q-h2 font-bold">أولاً: الافتتاح</h3>
              <p className="m-0 text-q-ui opacity-85">بنود إجرائية يقرّها المجلس قبل الشروع في جدول الأعمال.</p>
            </div>
            <span className="rounded-full border border-q-on-stage px-3 py-1 text-q-caption font-bold tabular-nums">{doneCount.toLocaleString("ar-SA-u-nu-latn")} من {list.length.toLocaleString("ar-SA-u-nu-latn")} أُقرّت</span>
          </div>
          <Stepper items={list} shownKey={shown.key} onShow={setPicked} />
        </header>
        <article key={shown.key} aria-labelledby="opening-current-title" className="q-enter grid gap-5 rounded-q-card border border-q-border bg-q-surface p-5 shadow-sm sm:p-7">
          <header className="flex flex-wrap items-start justify-between gap-3 border-b border-q-border pb-4">
            <div className="grid gap-1">
              <span className="text-q-caption font-bold text-q-text-2">البند {FEMININE_ORDINAL[shown.order - 1] ?? shown.order} من بنود الافتتاح</span>
              <h4 id="opening-current-title" className="m-0 text-q-h2 font-bold text-q-text">{shown.title_ar}</h4>
            </div>
            <Badge tone={shown.status === "done" ? "success" : shown.status === "in_discussion" ? "live" : "neutral"}>{shown.status === "in_discussion" && <span className="q-live-dot h-2 w-2 rounded-full bg-q-live" aria-hidden="true" />}{STATUS_LABEL[shown.status]}</Badge>
          </header>
          {shown.status === "pending" && <ReadyPanel item={shown} canRun={canRun} current={shown.key === current?.key} activity={activity} onOpen={onOpen} />}
          {shown.status !== "pending" && loading && <p role="status" className="m-0 text-q-ui text-q-text-2">جارٍ تحميل محتوى البند…</p>}
          {shown.status !== "pending" && error && <div className="grid gap-2"><InlineMessage tone="error">{error}</InlineMessage><div><Button variant="secondary" onClick={() => setRetry((n) => n + 1)}>إعادة المحاولة</Button></div></div>}
          {shown.status !== "pending" && view && <>
            {shown.key === "agenda_approval" && <AgendaApprovalView agenda={view.agenda ?? []} />}
            {shown.key === "agenda_approval" && shown.status === "in_discussion" && canRun && onAddTopic && <div className="flex flex-wrap items-center gap-3"><Button variant="secondary" onClick={onAddTopic}><Plus size={18} aria-hidden="true" />إضافة موضوع قبل الإقرار</Button><span className="text-q-caption text-q-text-2">يدخل «ما يستجد من أعمال» ويُقرّه المجلس مع الجدول.</span></div>}
            {shown.key === "previous_minutes_approval" && <PreviousMinutesView meetingId={meetingId} view={view} onChanged={() => setRetry((n) => n + 1)} />}
            {shown.key === "previous_decisions_follow_up" && <PreviousDecisionsView meetingId={meetingId} view={view} onChanged={() => setRetry((n) => n + 1)} />}
            {shown.status === "in_discussion" && <ResolutionPanel key={shown.key} item={shown} defaultText={view.default_resolution_text} canRun={canRun} activity={activity} onConfirm={onConfirm} />}
            {shown.status === "done" && <section className="flex items-start gap-3 rounded-q-card bg-q-success-soft p-5">
              <span className="grid h-10 w-10 shrink-0 place-items-center rounded-full bg-q-success text-q-on-success"><BadgeCheck size={22} aria-hidden="true" /></span>
              <div className="grid gap-1">
                <h4 className="m-0 text-q-ui font-bold text-q-success">الصيغة المقرّة{shown.resolution_edited ? " (بعد تعديل الصيغة الافتراضية)" : ""}</h4>
                {shown.resolution_text ? <p className="q-reading m-0 text-q-body text-q-text">{shown.resolution_text}</p> : <p className="m-0 text-q-ui text-q-text-2">أُقرّ هذا البند قبل حفظ نص الإقرار.</p>}
                {shown.completed_by_name_ar && <p className="m-0 text-q-caption text-q-text-2">أقرّه: {shown.completed_by_name_ar}</p>}
              </div>
            </section>}
          </>}
        </article>
      </div>
      {aside && <aside aria-label="طاولة المجلس" className="min-w-0">{aside}</aside>}
    </div>
  </div>;
}
