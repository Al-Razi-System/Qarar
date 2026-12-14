"use client";

import { useCallback, useEffect, useEffectEvent, useRef, useState } from "react";
import { Check, FilePenLine, FileSignature, History, LoaderCircle, LockKeyhole, Unlock, X } from "lucide-react";
import { Button } from "@/shared/ui/button";
import { Dialog } from "@/shared/ui/dialog";
import { InlineMessage } from "@/shared/ui/inline-message";
import { InstructionEditor } from "@/shared/ui/instruction-editor";
import { SegmentedControl } from "@/shared/ui/segmented-control";
import { SignaturePad, type SignatureStrokes } from "@/shared/ui/signature-pad";
import { TextArea } from "@/shared/ui/text-area";
import { readSavedSignature, type SavedSignature } from "@/shared/lib/saved-signature";
import { meetingRpc } from "../api/meetings-client";
import { AMENDMENT_KIND_LABELS, OPENABLE_AMENDMENT_KINDS, asMinutesAmendments, type MinutesAmendmentKind, type MinutesAmendments, type OpenMinutesAmendment } from "../model/minutes-amendments";
import { plainMinutesText } from "../model/minutes-decisions";
import { MinutesPdfPreview } from "./minutes-pdf-preview";

const KIND_OPTIONS = ([...OPENABLE_AMENDMENT_KINDS] as MinutesAmendmentKind[]).map((value) => ({ value, label: AMENDMENT_KIND_LABELS[value] }));
const SAVE_DELAY_MS = 2_000;
const dateTime = (value: string | null) => value ? new Intl.DateTimeFormat("ar-SA-u-ca-gregory-nu-latn", { dateStyle: "medium", timeStyle: "short" }).format(new Date(value)) : "";
const errorText = (error: unknown, fallback: string) => error instanceof Error && error.message ? error.message : fallback;

type SaveState = { state: "idle" | "pending" | "saving" | "saved" } | { state: "failed"; text: string };

/**
 * Approved minutes may be rewritten for a spelling, wording or language error. The council chair and rapporteur edit
 * the text and both sign; only then does it become the official text. Every reader sees the amendments applied.
 */
export function MinutesAmendmentsPanel({ meetingId, onApplied }: { meetingId: string; onApplied: () => void }) {
  const [data, setData] = useState<MinutesAmendments | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [starting, setStarting] = useState(false);
  const [kind, setKind] = useState<MinutesAmendmentKind>("spelling");
  const [reason, setReason] = useState("");
  const [pending, setPending] = useState(false);
  const [actionError, setActionError] = useState<string | null>(null);

  const read = useCallback(() => meetingRpc("get_minutes_amendments_v2", { p_meeting_id: meetingId })
    .then((value) => ({ data: asMinutesAmendments(value), error: null }), (error) => ({ data: null, error: errorText(error, "تعذر تحميل تعديلات المحضر.") })), [meetingId]);
  const load = useCallback(async () => {
    const result = await read();
    if (result.data) setData(result.data);
    setLoadError(result.error);
  }, [read]);
  useEffect(() => {
    let alive = true;
    read().then((result) => { if (!alive) return; if (result.data) setData(result.data); setLoadError(result.error); });
    return () => { alive = false; };
  }, [read]);

  async function start() {
    setPending(true); setActionError(null);
    try {
      await meetingRpc("start_minutes_amendment_v2", { p_meeting_id: meetingId, p_kind: kind, p_reason: reason.trim(), p_idempotency_key: crypto.randomUUID() });
      setStarting(false); setReason(""); await load();
    } catch (error) { setActionError(errorText(error, "تعذر فتح التعديل.")); }
    finally { setPending(false); }
  }

  if (!data) return loadError
    ? <InlineMessage tone="error">{loadError} <button type="button" className="font-bold underline" onClick={() => void load()}>إعادة المحاولة</button></InlineMessage>
    : <p role="status" className="flex items-center gap-2 text-q-caption text-q-text-2"><LoaderCircle size={14} className="animate-spin" aria-hidden="true" />جارٍ تحميل تعديلات المحضر…</p>;
  if (!data.viewer_can_amend && !data.applied.length) return null;

  return <section aria-labelledby="minutes-amendments-title" className="space-y-4 rounded-q-card border border-q-border bg-q-surface p-4 sm:p-5">
    <header className="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h3 id="minutes-amendments-title" className="flex items-center gap-2 text-q-ui font-bold text-q-text"><FilePenLine size={18} aria-hidden="true" />تعديلات المحضر بعد اعتماده</h3>
        <p className="mt-1 text-q-caption text-q-text-2">تصحيح إملائي أو صياغي أو لغوي يوقّعه رئيس المجلس ومقرره، ويُذكر في صفحة غلاف المحضر. النص الأصلي وتواقيع الأعضاء محفوظة.</p>
      </div>
      {data.viewer_can_amend && !data.open && !starting && <Button variant="secondary" type="button" onClick={() => { setStarting(true); setActionError(null); }}><FilePenLine size={15} />تعديل المحضر المعتمد</Button>}
    </header>

    {starting && <div className="space-y-3 rounded-q-control border border-q-primary bg-q-surface-2/50 p-4">
      <SegmentedControl label="نوع التعديل" options={KIND_OPTIONS} value={kind} onChange={setKind} disabled={pending} />
      <TextArea label="سبب التعديل" value={reason} maxLength={1000} disabled={pending} onChange={(event) => setReason(event.target.value)}
        placeholder="مثلاً: تصحيح اسم الطالب في البند الثالث" hint="عشرة أحرف على الأقل. يظهر السبب في بيان التعديل على غلاف المحضر." />
      {actionError && <InlineMessage tone="error">{actionError}</InlineMessage>}
      <div className="flex flex-wrap gap-2">
        <Button variant="primary" type="button" onClick={() => void start()} disabled={reason.trim().length < 10} pending={pending} pendingLabel="جارٍ الفتح…">فتح التعديل</Button>
        <Button variant="secondary" type="button" onClick={() => setStarting(false)} disabled={pending}>تراجع</Button>
      </div>
    </div>}

    {data.open && <OpenAmendment key={data.open.id} meetingId={meetingId} amendment={data.open} role={data.viewer_role} onChanged={load}
      onApplied={async () => { await load(); onApplied(); }} />}

    {data.applied.length > 0 && <div>
      <h4 className="mb-2 flex items-center gap-2 text-q-caption font-bold text-q-text"><History size={15} aria-hidden="true" />التعديلات المعتمدة</h4>
      <ol className="space-y-2">{data.applied.map((amendment) => <li key={amendment.id} className="rounded-q-control border border-q-border bg-q-surface-2/40 p-3 text-q-caption leading-6 text-q-text">
        <p><strong>التعديل {amendment.amendment_no}</strong> · {AMENDMENT_KIND_LABELS[amendment.kind]} · {dateTime(amendment.applied_at)}</p>
        <p className="text-q-text-2">{amendment.reason}</p>
        <p className="text-q-text-2">وقّعه رئيس المجلس {amendment.chair_name_ar} ومقرره {amendment.rapporteur_name_ar}.</p>
      </li>)}</ol>
    </div>}
  </section>;
}

function OpenAmendment({ meetingId, amendment, role, onChanged, onApplied }: {
  meetingId: string; amendment: OpenMinutesAmendment; role: "chair" | "rapporteur" | null; onChanged: () => Promise<void>; onApplied: () => Promise<void>;
}) {
  const [text, setText] = useState(amendment.content);
  const [save, setSave] = useState<SaveState>({ state: "idle" });
  const [unlocked, setUnlocked] = useState(amendment.status === "draft");
  const [signing, setSigning] = useState(false);
  const [cancelling, setCancelling] = useState(false);
  const versionRef = useRef(amendment.updated_at);
  const [version, setVersion] = useState(amendment.updated_at);
  const textRef = useRef(amendment.content);
  const dirtyRef = useRef(false);
  const timerRef = useRef<number | null>(null);
  const signed = { chair: Boolean(amendment.chair_signed_at), rapporteur: Boolean(amendment.rapporteur_signed_at) };

  async function saveNow(): Promise<boolean> {
    if (timerRef.current !== null) { window.clearTimeout(timerRef.current); timerRef.current = null; }
    if (!dirtyRef.current) return true;
    const snapshot = textRef.current;
    if (plainMinutesText(snapshot).length < 20) { setSave({ state: "failed", text: "نص المحضر قصير جداً؛ لا يُحفظ محضر فارغ." }); return false; }
    setSave({ state: "saving" });
    try {
      const result = await meetingRpc<{ updated_at: string }>("save_minutes_amendment_v2", { p_amendment_id: amendment.id, p_content: snapshot, p_expected_updated_at: versionRef.current });
      versionRef.current = result.updated_at; setVersion(result.updated_at);
      if (textRef.current === snapshot) dirtyRef.current = false;
      setSave({ state: "saved" });
      return !dirtyRef.current;
    } catch (error) { setSave({ state: "failed", text: errorText(error, "تعذر حفظ التعديل.") }); return false; }
  }
  const flush = useEffectEvent(() => void saveNow());
  useEffect(() => () => { if (timerRef.current !== null) { window.clearTimeout(timerRef.current); flush(); } }, []);

  function change(value: string) {
    dirtyRef.current = true; textRef.current = value; setText(value); setSave({ state: "pending" });
    if (timerRef.current !== null) window.clearTimeout(timerRef.current);
    timerRef.current = window.setTimeout(() => { timerRef.current = null; void saveNow(); }, SAVE_DELAY_MS);
  }

  const mySlotTaken = amendment.viewer_slot_taken || amendment.viewer_signed;
  const unchanged = plainMinutesText(text) === plainMinutesText(amendment.content_before);
  const signBlocked = mySlotTaken ? "وقّعت على هذا التعديل." : unchanged ? "عدّل نص المحضر قبل التوقيع." : null;

  return <div className="space-y-3 rounded-q-control border border-q-primary p-3 sm:p-4">
    <div className="flex flex-wrap items-center justify-between gap-2 text-q-caption">
      <p className="font-bold text-q-text">التعديل {amendment.amendment_no} · {AMENDMENT_KIND_LABELS[amendment.kind]} · <span className="font-normal text-q-text-2">{amendment.reason}</span></p>
      <p className="flex flex-wrap gap-3 text-q-text-2">
        <SignedMark label="رئيس المجلس" name={amendment.chair_name_ar} done={signed.chair} />
        <SignedMark label="مقرر المجلس" name={amendment.rapporteur_name_ar} done={signed.rapporteur} />
      </p>
    </div>
    {!unlocked && <InlineMessage tone="warning">
      <span className="flex flex-wrap items-center gap-2"><LockKeyhole size={14} aria-hidden="true" />النص مقفل لأن التعديل وُقّع. أي تغيير عليه يُسقط التوقيع الموجود.
        <Button variant="secondary" type="button" onClick={() => setUnlocked(true)}><Unlock size={14} />تعديل النص وإسقاط التوقيع</Button></span>
    </InlineMessage>}
    {unlocked
      ? <InstructionEditor label="نص المحضر المعدّل" optional={false} tall tables document limit={200000} value={text} onChange={change}
          hint="يُحفظ كل تعديل تلقائياً. تبويب «معاينة PDF» يعرض المحضر كما سيُطبع مع بيان التعديل."
          previewLabel="معاينة PDF" preview={<MinutesPdfPreview meetingId={meetingId} query={`amendment=${amendment.id}`} prepare={saveNow} />} />
      : <MinutesPdfPreview meetingId={meetingId} query={`amendment=${amendment.id}`} prepare={async () => true} />}
    <SaveLine save={save} />
    <div className="flex flex-wrap items-center gap-2">
      <Button variant="success" type="button" disabled={Boolean(signBlocked) || save.state === "saving"} onClick={() => void saveNow().then((ok) => { if (ok) setSigning(true); })}>
        <FileSignature size={15} />توقيع التعديل {role === "chair" ? "بصفتك رئيس المجلس" : "بصفتك مقرر المجلس"}
      </Button>
      <Button variant="ghost" type="button" onClick={() => setCancelling(true)}><X size={15} />إلغاء التعديل</Button>
      {signBlocked && <span className="text-q-caption text-q-text-2">{signBlocked}</span>}
    </div>
    {signing && <SignDialog amendmentId={amendment.id} version={version} onClose={() => setSigning(false)}
      onSigned={async (applied) => { setSigning(false); if (applied) await onApplied(); else await onChanged(); }} />}
    {cancelling && <CancelDialog amendmentId={amendment.id} version={version} onClose={() => setCancelling(false)} onCancelled={async () => { setCancelling(false); await onChanged(); }} />}
  </div>;
}

function SignedMark({ label, name, done }: { label: string; name: string | null; done: boolean }) {
  return <span className={`inline-flex items-center gap-1 ${done ? "font-bold text-q-success" : ""}`}>{done ? <Check size={14} aria-hidden="true" /> : null}{label}: {done ? `وقّع (${name ?? ""})` : "لم يوقّع بعد"}</span>;
}

function SaveLine({ save }: { save: SaveState }) {
  if (save.state === "idle") return <p role="status" className="text-q-caption text-q-text-2">يُحفظ كل تعديل على النص تلقائياً.</p>;
  if (save.state === "pending" || save.state === "saving") return <p role="status" className="flex items-center gap-2 text-q-caption text-q-text-2"><LoaderCircle size={14} className="animate-spin" aria-hidden="true" />جارٍ الحفظ…</p>;
  if (save.state === "failed") return <InlineMessage tone="error">{save.text}</InlineMessage>;
  return <p role="status" className="flex items-center gap-2 text-q-caption font-bold text-q-success"><Check size={14} aria-hidden="true" />حُفظ التعديل.</p>;
}

function SignDialog({ amendmentId, version, onClose, onSigned }: { amendmentId: string; version: string; onClose: () => void; onSigned: (applied: boolean) => Promise<void> }) {
  const [signature, setSignature] = useState<SignatureStrokes>([]);
  const [confirmed, setConfirmed] = useState(false);
  const [saved, setSaved] = useState<SavedSignature | null>(null);
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => { readSavedSignature().then(setSaved, () => setSaved(null)); }, []);
  async function sign() {
    setPending(true); setError(null);
    try {
      const result = await meetingRpc<{ applied: boolean }>("sign_minutes_amendment_v2", { p_amendment_id: amendmentId, p_signature_strokes: signature, p_confirm_no_substance: confirmed, p_expected_updated_at: version });
      await onSigned(Boolean(result?.applied));
    } catch (reason) { setError(errorText(reason, "تعذر التوقيع على التعديل.")); }
    finally { setPending(false); }
  }
  return <Dialog title="التوقيع على تعديل المحضر" onClose={onClose} closeDisabled={pending}>
    <p className="mb-3 text-q-caption leading-6 text-q-text-2">يصبح النص المعدّل هو النص الرسمي للمحضر بعد توقيع رئيس المجلس ومقرره كليهما، ويُذكر التعديل بتوقيعيكما في صفحة الغلاف.</p>
    {saved?.has_signature && saved.strokes && <Button variant="secondary" type="button" className="mb-2" disabled={pending} onClick={() => setSignature(saved.strokes ?? [])}><FileSignature size={15} />استخدام توقيعي المحفوظ</Button>}
    <SignaturePad value={signature} onChange={setSignature} disabled={pending} />
    <label className="mt-3 flex items-start gap-2 text-q-caption leading-6 text-q-text">
      <input type="checkbox" className="mt-1.5 h-4 w-4" checked={confirmed} disabled={pending} onChange={(event) => setConfirmed(event.target.checked)} />
      أؤكد أن التعديل إملائي أو صياغي أو لغوي، ولا يغيّر شيئاً مما أقرّه المجلس.
    </label>
    {error && <InlineMessage tone="error" className="mt-3">{error}</InlineMessage>}
    <div className="mt-4 flex gap-2">
      <Button variant="success" type="button" onClick={() => void sign()} disabled={!signature.length || !confirmed} pending={pending} pendingLabel="جارٍ التوقيع…">توقيع التعديل</Button>
      <Button variant="secondary" type="button" onClick={onClose} disabled={pending}>تراجع</Button>
    </div>
  </Dialog>;
}

function CancelDialog({ amendmentId, version, onClose, onCancelled }: { amendmentId: string; version: string; onClose: () => void; onCancelled: () => Promise<void> }) {
  const [reason, setReason] = useState("");
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  async function cancel() {
    setPending(true); setError(null);
    try { await meetingRpc("cancel_minutes_amendment_v2", { p_amendment_id: amendmentId, p_reason: reason.trim(), p_expected_updated_at: version }); await onCancelled(); }
    catch (reasonError) { setError(errorText(reasonError, "تعذر إلغاء التعديل.")); }
    finally { setPending(false); }
  }
  return <Dialog title="إلغاء تعديل المحضر" onClose={onClose} closeDisabled={pending}>
    <p className="mb-3 text-q-caption leading-6 text-q-text-2">يبقى نص المحضر الرسمي كما هو، ويُحفظ التعديل الملغى في السجل.</p>
    <TextArea label="سبب الإلغاء" value={reason} maxLength={500} disabled={pending} onChange={(event) => setReason(event.target.value)} hint="خمسة أحرف على الأقل." />
    {error && <InlineMessage tone="error" className="mt-3">{error}</InlineMessage>}
    <div className="mt-4 flex gap-2">
      <Button variant="danger" type="button" onClick={() => void cancel()} disabled={reason.trim().length < 5} pending={pending} pendingLabel="جارٍ الإلغاء…">إلغاء التعديل</Button>
      <Button variant="secondary" type="button" onClick={onClose} disabled={pending}>تراجع</Button>
    </div>
  </Dialog>;
}
