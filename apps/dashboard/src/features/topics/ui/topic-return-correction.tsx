"use client";

import { useState } from "react";
import { FilePen, History, Paperclip, Undo2 } from "lucide-react";
import { Badge } from "@/shared/ui/badge";
import { Button } from "@/shared/ui/button";
import { Card } from "@/shared/ui/card";
import { Dialog } from "@/shared/ui/dialog";
import { InlineMessage } from "@/shared/ui/inline-message";
import { TextArea } from "@/shared/ui/text-area";

export type CorrectionLocation = "title_ar" | "description" | "attachments";
export type CorrectionKind = "clerical" | "substantive";
type VersionAttachment = { id: string; file_name: string };
export type TopicVersion = { version_no: number; title_ar: string; title_en?: string | null; description?: string | null; attachments: VersionAttachment[]; created_at: string; created_by_name_ar?: string | null };
export type ReturnCorrectionView = {
  can_return: boolean;
  return_unavailable_reason?: string | null;
  expected_version?: number | null;
  is_submitter: boolean;
  topic_updated_at: string;
  current: { title_ar: string; description?: string | null; attachments: VersionAttachment[] };
  open_correction: null | { id: string; kind: CorrectionKind; locations: CorrectionLocation[]; reason: string; requested_at: string; requested_by_name_ar?: string | null; from_unit_name_ar?: string | null; from_version_no: number };
  corrections: Array<{ id: string; kind: CorrectionKind; locations: CorrectionLocation[]; reason: string; status: "open" | "resubmitted"; from_unit_name_ar?: string | null; from_version_no: number; to_version_no?: number | null }>;
  versions: TopicVersion[];
};

/** The read's shape, checked before the page relies on it; anything else is treated as unavailable. */
export function asReturnCorrectionView(value: unknown): ReturnCorrectionView | null {
  if (!value || typeof value !== "object" || Array.isArray(value)) return null;
  const view = value as Partial<ReturnCorrectionView>;
  return Array.isArray(view.versions) && Array.isArray(view.corrections) && view.current && typeof view.current === "object" ? view as ReturnCorrectionView : null;
}

export const locationLabels: Record<CorrectionLocation, string> = { title_ar: "العنوان", description: "الوصف", attachments: "المرفقات" };
export const kindLabels: Record<CorrectionKind, string> = { clerical: "تصحيح شكلي", substantive: "تعديل جوهري" };

export type VersionChange = { label: string; before: string; after: string };

/** What changed from one version of a topic to the next, in the council's words. */
export function versionChanges(before: Pick<TopicVersion, "title_ar" | "description" | "attachments">, after: Pick<TopicVersion, "title_ar" | "description" | "attachments">): VersionChange[] {
  const changes: VersionChange[] = [];
  if (before.title_ar !== after.title_ar) changes.push({ label: "العنوان", before: before.title_ar, after: after.title_ar });
  if ((before.description ?? "") !== (after.description ?? "")) changes.push({ label: "الوصف", before: before.description || "—", after: after.description || "—" });
  const beforeIds = new Set(before.attachments.map((file) => file.id));
  const afterIds = new Set(after.attachments.map((file) => file.id));
  const removed = before.attachments.filter((file) => !afterIds.has(file.id)).map((file) => file.file_name);
  const added = after.attachments.filter((file) => !beforeIds.has(file.id)).map((file) => file.file_name);
  if (removed.length || added.length) changes.push({ label: "المرفقات", before: removed.length ? `حُذف: ${removed.join("، ")}` : "—", after: added.length ? `أُضيف: ${added.join("، ")}` : "—" });
  return changes;
}

/** The chair of the council holding the topic returns it to its submitter, naming the kind and the places. */
export function ReturnForCorrectionAction({ view, onReturn }: { view: ReturnCorrectionView; onReturn: (input: { kind: CorrectionKind; locations: CorrectionLocation[]; reason: string }) => Promise<void> }) {
  const [open, setOpen] = useState(false);
  const [kind, setKind] = useState<CorrectionKind | null>(null);
  const [locations, setLocations] = useState<CorrectionLocation[]>([]);
  const [reason, setReason] = useState("");
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const missing = !kind ? "اختر نوع الإعادة." : !locations.length ? "حدد ما يُصحَّح." : reason.trim().length < 10 ? "اكتب المطلوب تصحيحه في عشرة أحرف على الأقل." : null;

  if (!view.can_return) return view.return_unavailable_reason ? <p className="text-q-caption text-q-text-2">لا تُتاح الإعادة للتصحيح الآن: {view.return_unavailable_reason}</p> : null;
  async function submit() {
    if (missing || !kind || pending) return;
    setPending(true); setError(null);
    try { await onReturn({ kind, locations, reason: reason.trim() }); setOpen(false); }
    catch (cause) { setError(cause instanceof Error ? cause.message : "تعذرت إعادة الموضوع. أعد المحاولة."); }
    finally { setPending(false); }
  }
  return <>
    <Button variant="secondary" onClick={() => { setOpen(true); setKind(null); setLocations([]); setReason(""); setError(null); }}><Undo2 size={16} />إعادة الموضوع لمقدّمه للتصحيح</Button>
    {open && <Dialog title="إعادة الموضوع لمقدّمه للتصحيح" description="يعدّل المقدّم ما تحدده هنا فقط، ويُحفظ الموضوع الحالي نسخةً لا تتغير. المحاضر والقرارات السابقة تبقى كما هي." onClose={() => { if (!pending) setOpen(false); }} closeDisabled={pending}
      footer={<><Button variant="secondary" onClick={() => setOpen(false)} disabled={pending}>إلغاء</Button><Button variant="primary" onClick={() => void submit()} disabled={Boolean(missing)} pending={pending} pendingLabel="جارٍ الإعادة…">إعادة الموضوع</Button></>}>
      <fieldset className="space-y-2">
        <legend className="text-q-ui font-bold text-q-text">نوع الإعادة</legend>
        <label className="flex cursor-pointer items-start gap-3 rounded-q-control border border-q-border p-3"><input type="radio" name="correction-kind" checked={kind === "clerical"} onChange={() => setKind("clerical")} className="mt-1" /><span><strong className="block text-q-ui">تصحيح شكلي</strong><span className="text-q-caption text-q-text-2">خطأ إملائي أو في اسم أو رقم أو تاريخ. يعود الموضوع بعد تصحيحه إلى هذا المجلس.</span></span></label>
        <label className="flex cursor-pointer items-start gap-3 rounded-q-control border border-q-border p-3"><input type="radio" name="correction-kind" checked={kind === "substantive"} onChange={() => setKind("substantive")} className="mt-1" /><span><strong className="block text-q-ui">تعديل جوهري</strong><span className="text-q-caption text-q-text-2">تغيير الطلب أو نطاقه. يبدأ الموضوع بعد تعديله من أول مجلس في مساره، لأن موافقاته السابقة كانت على النسخة القديمة.</span></span></label>
      </fieldset>
      <fieldset className="mt-4 space-y-2">
        <legend className="text-q-ui font-bold text-q-text">ما يُصحَّح</legend>
        <div className="flex flex-wrap gap-2">{(Object.keys(locationLabels) as CorrectionLocation[]).map((location) => <label key={location} className="flex min-h-11 cursor-pointer items-center gap-2 rounded-q-control border border-q-border px-3"><input type="checkbox" checked={locations.includes(location)} onChange={(event) => setLocations((current) => event.target.checked ? [...current, location] : current.filter((item) => item !== location))} />{locationLabels[location]}</label>)}</div>
      </fieldset>
      <div className="mt-4"><TextArea label="المطلوب تصحيحه" value={reason} rows={3} onChange={(event) => setReason(event.target.value)} placeholder="مثال: تصحيح أسماء الطلاب حسب الكشف المعتمد من القسم" hint="يصل هذا النص إلى مقدّم الموضوع." /></div>
      {missing && <p className="mt-3 text-q-caption text-q-text-2">{missing}</p>}
      {error && <InlineMessage tone="error" className="mt-3">{error}</InlineMessage>}
    </Dialog>}
  </>;
}

/** The submitter's side of an open correction: the council's request and the places they may edit. */
export function SubmitterCorrectionPanel({ view, attachments, attachmentBusy, onSave, onUpload, onRemove }: {
  view: ReturnCorrectionView;
  attachments: Array<{ id: string; file_name: string }>;
  attachmentBusy: boolean;
  onSave: (input: { titleAr: string | null; description: string | null }) => Promise<void>;
  onUpload: (file: File) => Promise<void> | void;
  onRemove: (attachmentId: string) => Promise<void> | void;
}) {
  const correction = view.open_correction;
  const [title, setTitle] = useState(view.current.title_ar);
  const [description, setDescription] = useState(view.current.description ?? "");
  const [pending, setPending] = useState(false);
  const [result, setResult] = useState<{ tone: "success" | "error"; text: string } | null>(null);
  if (!correction) return null;
  const may = (location: CorrectionLocation) => correction.locations.includes(location);
  const changed = (may("title_ar") && title.trim() !== view.current.title_ar) || (may("description") && description.trim() !== (view.current.description ?? "").trim());
  const titleShort = may("title_ar") && title.trim().length < 5;

  async function save() {
    if (!correction || pending || !changed || titleShort) return;
    setPending(true); setResult(null);
    try {
      await onSave({ titleAr: may("title_ar") ? title.trim() : null, description: may("description") ? description.trim() : null });
      setResult({ tone: "success", text: "حُفظ التصحيح. أعد إرسال الموضوع حين تنتهي." });
    } catch (cause) { setResult({ tone: "error", text: cause instanceof Error ? cause.message : "تعذر حفظ التصحيح." }); }
    finally { setPending(false); }
  }

  return <Card className="space-y-4 rounded-q-card border border-q-warning bg-q-surface p-5">
    <div className="flex flex-wrap items-center gap-2"><FilePen size={18} className="text-q-warning" /><h3 className="text-q-ui font-bold text-q-text">{view.is_submitter ? "صحّح الموضوع ثم أعد إرساله" : "الموضوع معاد لمقدّمه للتصحيح"}</h3><Badge tone="warning">{kindLabels[correction.kind]}</Badge></div>
    <dl className="grid gap-2 text-q-caption sm:grid-cols-2">
      <div><dt className="font-bold text-q-text-2">أعاده</dt><dd className="text-q-text">{correction.from_unit_name_ar ?? "المجلس"}{correction.requested_by_name_ar ? ` · ${correction.requested_by_name_ar}` : ""}</dd></div>
      <div><dt className="font-bold text-q-text-2">ما يُصحَّح</dt><dd className="text-q-text">{correction.locations.map((location) => locationLabels[location]).join("، ")}</dd></div>
      <div className="sm:col-span-2"><dt className="font-bold text-q-text-2">المطلوب</dt><dd className="whitespace-pre-line text-q-text">{correction.reason}</dd></div>
    </dl>
    <p className="text-q-caption text-q-text-2">{correction.kind === "clerical" ? "بعد إعادة الإرسال يعود الموضوع إلى المجلس الذي أعاده، ويرى التغييرات بجانب النص السابق." : "بعد إعادة الإرسال يبدأ الموضوع من أول مجلس في مساره، لأن الطلب تغيّر."} النسخة السابقة تُحفظ كما هي.</p>
    {view.is_submitter && <>
      {may("title_ar") && <label className="block"><span className="text-q-ui font-bold text-q-text">العنوان</span><input value={title} onChange={(event) => { setTitle(event.target.value); setResult(null); }} disabled={pending} className="mt-1.5 h-11 w-full rounded-q-control border border-q-border bg-q-surface px-3 text-q-ui" maxLength={300} />{titleShort && <span className="mt-1 block text-q-caption text-q-danger">العنوان خمسة أحرف على الأقل.</span>}</label>}
      {may("description") && <TextArea label="الوصف" value={description} rows={6} disabled={pending} onChange={(event) => { setDescription(event.target.value); setResult(null); }} />}
      {(may("title_ar") || may("description")) && <div className="flex flex-wrap items-center gap-3"><Button variant="primary" onClick={() => void save()} disabled={!changed || titleShort} pending={pending} pendingLabel="جارٍ الحفظ…">حفظ التصحيح</Button>{!changed && <span className="text-q-caption text-q-text-2">عدّل ما طلبه المجلس ليُتاح الحفظ.</span>}</div>}
      {may("attachments") && <div className="space-y-2"><p className="text-q-ui font-bold text-q-text">المرفقات</p>
        <ul className="m-0 list-none space-y-1 p-0">{attachments.map((file) => <li key={file.id} className="flex items-center justify-between gap-2 rounded-q-control border border-q-border px-3 py-2 text-q-caption"><span className="truncate">{file.file_name}</span><Button variant="ghost" disabled={attachmentBusy} onClick={() => void onRemove(file.id)}>حذف</Button></li>)}</ul>
        <label className={`inline-flex min-h-11 cursor-pointer items-center gap-2 rounded-q-control border border-q-border px-4 text-q-ui font-bold text-q-link ${attachmentBusy ? "pointer-events-none opacity-50" : ""}`}><Paperclip size={16} />{attachmentBusy ? "جارٍ الرفع…" : "إرفاق الملف المصحَّح"}<input type="file" className="sr-only" aria-label="إرفاق الملف المصحَّح" disabled={attachmentBusy} onChange={(event) => { const file = event.target.files?.[0]; if (file) void onUpload(file); event.target.value = ""; }} /></label></div>}
      {result && <InlineMessage tone={result.tone}>{result.text}</InlineMessage>}
    </>}
  </Card>;
}

/** Every version of the topic, with what changed from the one before; earlier minutes and decisions keep theirs. */
export function TopicVersionsPanel({ versions, view }: { versions: TopicVersion[]; view: ReturnCorrectionView }) {
  if (versions.length < 2 && !view.open_correction) return null;
  const pendingChanges = view.open_correction && versions.length ? versionChanges(versions[versions.length - 1], view.current) : [];
  return <Card className="space-y-4 rounded-q-card border border-q-border bg-q-surface p-5">
    <div className="flex items-center gap-2"><History size={18} className="text-q-link" /><h3 className="text-q-ui font-bold text-q-text">نسخ الموضوع</h3></div>
    <p className="text-q-caption text-q-text-2">كل محضر وقرار سابق يبقى مرتبطاً بالنسخة التي نوقشت فيه.</p>
    {pendingChanges.length > 0 && <VersionChangeTable title="تصحيحات لم تُرسَل بعد" changes={pendingChanges} />}
    {versions.slice(1).map((version, index) => {
      const correction = view.corrections.find((item) => item.to_version_no === version.version_no);
      return <VersionChangeTable key={version.version_no} title={`النسخة ${version.version_no}${correction ? ` · ${kindLabels[correction.kind]}` : ""}${correction?.from_unit_name_ar ? ` بطلب ${correction.from_unit_name_ar}` : ""}`} changes={versionChanges(versions[index], version)} />;
    }).reverse()}
  </Card>;
}

function VersionChangeTable({ title, changes }: { title: string; changes: VersionChange[] }) {
  return <section className="rounded-q-control border border-q-border">
    <h4 className="border-b border-q-border px-4 py-2 text-q-caption font-bold text-q-text">{title}</h4>
    {changes.length === 0 ? <p className="px-4 py-3 text-q-caption text-q-text-2">لا فرق في النص أو المرفقات.</p> :
      <div className="divide-y divide-q-border">{changes.map((change) => <div key={change.label} className="grid gap-2 px-4 py-3 text-q-caption sm:grid-cols-[6rem_1fr_1fr]">
        <strong className="text-q-text">{change.label}</strong>
        <div><span className="block font-bold text-q-text-2">قبل</span><p className="m-0 whitespace-pre-line text-q-text-2 line-through decoration-q-danger/60">{change.before}</p></div>
        <div><span className="block font-bold text-q-text-2">بعد</span><p className="m-0 whitespace-pre-line text-q-text">{change.after}</p></div>
      </div>)}</div>}
  </section>;
}
