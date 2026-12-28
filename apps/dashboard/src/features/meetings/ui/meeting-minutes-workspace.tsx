"use client";
import { Card } from "@/shared/ui/card";
import { Dialog } from "@/shared/ui/dialog";

import { Button } from "@/shared/ui/button";

import { useState } from "react";
import Link from "next/link";
import { ArrowLeft, CheckCircle2, Download, FileSignature, LoaderCircle, LockKeyhole, PenLine, RotateCcw, Send, ShieldCheck, Sparkles, Undo2 } from "lucide-react";
import { InlineMessage } from "@/shared/ui/inline-message";
import { Badge } from "@/shared/ui/badge";
import { TextArea } from "@/shared/ui/text-area";
import { InstructionEditor } from "@/shared/ui/instruction-editor";
import { MinutesPdfPreview } from "./minutes-pdf-preview";
import { AssignmentReleasePanel } from "./assignment-release-panel";
import { MinutesAmendmentsPanel } from "./minutes-amendments-panel";
import { InstructionContent } from "@/shared/content/instruction-content";
import type { MeetingDetail, MeetingMinutes, MinuteApproval, MinuteReturnRequest, MinutesEarlyApproval, SignatureStrokes } from "../model/meeting";
import { decisionsMissingFromMinutes, minutesWordingFor, plainMinutesText, type MinutesDecision } from "../model/minutes-decisions";
import { SignaturePad, sameSignature } from "@/shared/ui/signature-pad";
import { readSavedSignature, writeSavedSignature, type SavedSignature } from "@/shared/lib/saved-signature";

type ReturnDecision = "accept" | "reject";

export function MeetingMinutesWorkspace({ meeting, minutes, text, loading, onTextChange, onGenerate, onSave, onSubmit, onSign, onReturn, onDecideReturn, onWithdraw, onApproveEarly, onCancelReturn, onAdoptDecisionWording, saveStatus, onPreparePreview, onAmendmentApplied }: {
  /** Where the written text stands relative to the server, shown beside the save action. */
  saveStatus?: React.ReactNode;
  /** Saves the text on screen before the PDF preview is drawn; answers whether it was saved. */
  onPreparePreview?: () => Promise<boolean>;
  /** Reloads the minutes after an amendment becomes the official text. */
  onAmendmentApplied?: () => void;
  meeting: MeetingDetail; minutes: MeetingMinutes | null; text: string; loading: boolean;
  onTextChange: (value: string) => void; onGenerate: () => void; onSave: () => void; onSubmit: () => void;
  onSign: (approval: MinuteApproval, signature: SignatureStrokes) => Promise<void>;
  /** Files a reasoned return request for the council chair; the minutes do not change. */
  onReturn: (approval: MinuteApproval, reason: string) => Promise<void>;
  onDecideReturn: (request: MinuteReturnRequest, decision: ReturnDecision, note: string) => Promise<void>;
  onWithdraw: (reason: string) => Promise<void>;
  /** The council chair approves the minutes before every attendee has signed. */
  onApproveEarly: (reason: string) => Promise<void>;
  /** A signer cancels their own pending return request. */
  onCancelReturn: (request: MinuteReturnRequest) => Promise<void>;
  /** The chair or rapporteur makes the wording written in the minutes the decision's recorded text. */
  onAdoptDecisionWording?: (decision: MinutesDecision, wording: string) => Promise<void>;
}) {
  const [signing, setSigning] = useState<MinuteApproval | null>(null);
  const [signature, setSignature] = useState<SignatureStrokes>([]);
  const [signatureError, setSignatureError] = useState<string | null>(null);
  // The user's saved signature: loaded when the signing box opens, never placed in it without a click.
  const [saved, setSaved] = useState<SavedSignature | "loading" | "unavailable" | null>(null);
  // Offered after a hand-drawn signature is accepted: keep it for next time, or replace the saved one.
  const [offer, setOffer] = useState<{ strokes: SignatureStrokes; revision: number; replaces: boolean } | null>(null);
  const [offerState, setOfferState] = useState<{ pending: boolean; done: boolean; error: string | null }>({ pending: false, done: false, error: null });
  const [returning, setReturning] = useState<MinuteApproval | null>(null);
  const [returnReason, setReturnReason] = useState("");
  const [deciding, setDeciding] = useState<{ request: MinuteReturnRequest; decision: ReturnDecision } | null>(null);
  const [decisionNote, setDecisionNote] = useState("");
  const [withdrawing, setWithdrawing] = useState(false);
  const [withdrawReason, setWithdrawReason] = useState("");
  const [approvingEarly, setApprovingEarly] = useState(false);
  const [earlyReason, setEarlyReason] = useState("");
  const [cancelling, setCancelling] = useState<MinuteReturnRequest | null>(null);
  const [dialogError, setDialogError] = useState<string | null>(null);
  const [confirmingGenerate, setConfirmingGenerate] = useState(false);
  const canEdit = meeting.status === "waiting_for_minutes" && Boolean(minutes?.viewer_can_edit);
  const staleDecisions = decisionsMissingFromMinutes(text, minutes?.decisions);
  const final = minutes?.content_final ?? text;
  const approvals = minutes?.approvals ?? [];
  const approvedCount = approvals.filter((approval) => approval.approval_status === "approved").length;
  const myPendingApproval = approvals.find((approval) => approval.can_respond && approval.approval_status === "pending");
  const myApproval = approvals.find((approval) => approval.can_respond);
  const awaitingApproval = meeting.status === "waiting_for_approval";
  const returnRequests = minutes?.return_requests ?? [];
  const pendingReturns = minutes?.pending_return_requests ?? 0;
  const withdrawnVersions = minutes?.withdrawn_versions ?? 0;
  const early = minutes?.early_approval ?? null;
  const approvedByChair = minutes?.status === "approved" && minutes.approval_basis === "chair_before_all_signatures";
  const decisionNoteShort = deciding?.decision === "reject" && decisionNote.trim().length < 5;

  function openSigning(approval: MinuteApproval) {
    setSigning(approval); setSignature([]); setSignatureError(null); setOffer(null); setOfferState({ pending: false, done: false, error: null });
    setSaved("loading");
    readSavedSignature().then(setSaved, () => setSaved("unavailable"));
  }
  async function sign(approval: MinuteApproval) {
    try {
      await onSign(approval, signature);
      setSigning(null); setSignatureError(null);
      if (saved && typeof saved === "object" && !sameSignature(saved.strokes, signature)) setOffer({ strokes: signature, revision: saved.revision, replaces: saved.has_signature });
    } catch (error) { setSignatureError(error instanceof Error ? error.message : "تعذر حفظ التوقيع. حاول مرة أخرى."); }
  }
  async function keepSignature() {
    if (!offer || offerState.pending) return;
    setOfferState({ pending: true, done: false, error: null });
    try { await writeSavedSignature(offer.strokes, offer.revision); setOfferState({ pending: false, done: true, error: null }); }
    catch (error) { setOfferState({ pending: false, done: false, error: error instanceof Error ? error.message : "تعذر حفظ التوقيع." }); }
  }

  async function runDialog(action: () => Promise<void>, close: () => void) {
    setDialogError(null);
    try { await action(); close(); }
    catch (error) { setDialogError(error instanceof Error ? error.message : "تعذر تنفيذ العملية. حاول مرة أخرى."); }
  }

  return <section className="overflow-hidden rounded-[1.6rem] border border-q-border bg-q-surface ">
    <header className="flex flex-wrap items-center justify-between gap-4 border-b border-q-border bg-q-surface-2 p-5 sm:p-6">
      <div className="flex items-center gap-3"><span className="grid h-11 w-11 place-items-center rounded-q-control bg-q-primary text-q-on-primary"><FileSignature size={21} /></span><div><h3 className="mt-1 text-q-body font-bold text-q-text">محضر الاجتماع والمصادقات</h3>
<p className="text-q-caption font-bold text-q-text-2">الوثيقة الختامية للاجتماع</p><p className="mt-1 text-q-caption text-q-text-3">{canEdit ? "راجع نتائج البنود وأكمل صياغة المقرر قبل تثبيت النسخة النهائية." : meeting.status === "waiting_for_approval" ? "راجع النسخة النهائية ثم وقّع داخل طلب المصادقة الخاص بك." : "نسخة المحضر المعتمدة وسجل توقيعات الحاضرين."}</p></div></div>
      <div className="flex items-center gap-2"><StatusBadge status={minutes?.status ?? "draft"} />{!!approvals.length && <span className="rounded-full bg-q-surface px-3 py-1.5 text-q-caption font-bold text-q-link ">{approvedCount} / {approvals.length} توقيعات</span>}</div>
    </header>

    {loading ? <div className="grid min-h-64 place-items-center"><LoaderCircle className="animate-spin text-q-primary" size={28} /></div> : <div className="space-y-5 p-5 sm:p-6">
      {awaitingApproval && <section className={`flex flex-wrap items-center justify-between gap-4 rounded-q-control border p-4 sm:p-5 ${myPendingApproval ? "border-q-warning bg-q-surface-2" : "border-q-success bg-q-surface-2"}`}>
        <div className="flex items-center gap-3"><span className={`grid h-11 w-11 place-items-center rounded-q-control ${myPendingApproval ? "bg-q-warning-soft text-q-warning" : "bg-q-success-soft text-q-success"}`}>{myPendingApproval ? <PenLine size={20} /> : <ShieldCheck size={20} />}</span><div><p className="text-q-caption font-bold text-q-text-2">مصادقتي الشخصية</p><h4 className="mt-1 text-q-ui font-bold text-q-text">{myPendingApproval ? "المحضر بانتظار توقيعك" : "لا يوجد طلب توقيع معلق على حسابك"}</h4><p className="mt-1 text-q-caption text-q-text-2">{myPendingApproval ? "راجع النص النهائي أدناه ثم افتح مربع التوقيع لإتمام مصادقتك." : "إذا كنت قد وقعت، فقد حُفظ توقيعك وربط ببصمة هذه النسخة النهائية."}</p></div></div>
        {myPendingApproval && <Button variant="primary" type="submit" onClick={() => openSigning(myPendingApproval)} className="flex items-center gap-2 rounded-q-control px-5 py-3 font-bold transition "><PenLine size={15} />مراجعة المحضر والتوقيع</Button>}
      </section>}
      {awaitingApproval && pendingReturns > 0 && <InlineMessage tone="warning">يوجد طلب إعادة للمحضر قيد نظر رئيس المجلس. إن قبله، سُحبت هذه النسخة للتعديل وطُلب التوقيع على النسخة المعدلة.</InlineMessage>}
      {awaitingApproval && (returnRequests.length > 0 || minutes?.viewer_can_withdraw) && <ReturnRequestsPanel requests={returnRequests} canWithdraw={Boolean(minutes?.viewer_can_withdraw)} busy={loading}
        onDecide={(request, decision) => { setDeciding({ request, decision }); setDecisionNote(""); setDialogError(null); }}
        onWithdraw={() => { setWithdrawing(true); setWithdrawReason(""); setDialogError(null); }}
        onCancel={(request) => { setCancelling(request); setDialogError(null); }} />}
      {awaitingApproval && early?.is_chair && <EarlyApprovalPanel early={early} busy={loading} onApprove={() => { setApprovingEarly(true); setEarlyReason(""); setDialogError(null); }} />}
      {canEdit && withdrawnVersions > 0 && <InlineMessage tone="info">سُحبت {withdrawnVersions === 1 ? "نسخة سابقة" : `${withdrawnVersions} نسخ سابقة`} من المحضر للتعديل، وحُفظت توقيعاتها معها. بعد الإرسال يوقّع جميع الحاضرين هذه النسخة من جديد.</InlineMessage>}
      {canEdit ? <>
        <Card className="rounded-q-card border border-q-primary bg-q-surface-2/50 p-4"><div className="flex flex-wrap items-center justify-between gap-3"><div><h4 className="text-q-caption font-bold text-q-text">تجهيز المسودة من سجل الجلسة</h4><p className="mt-1 text-q-caption leading-5 text-q-text-2">يجمع الحضور المعتمد والبنود بالترتيب وملخص النتائج. هذه خطوة منظمة تمهّد لإرسال المحتوى إلى خدمة الذكاء الاصطناعي عند ربطها، ولا تدّعي توليدًا ذكيًا حاليًا.</p></div><Button variant="primary" type="submit" onClick={() => plainMinutesText(text).length > 0 ? setConfirmingGenerate(true) : onGenerate()} disabled={loading} className="flex items-center gap-2 rounded-q-control px-4 py-2.5 font-bold disabled:opacity-40"><Sparkles size={15} />تجهيز مسودة من بيانات الجلسة</Button></div></Card>
        <InstructionEditor label="نص المحضر الذي سيراجعه الحاضرون" optional={false} tall tables document limit={200000} value={text} onChange={onTextChange} hint="تبويب «معاينة PDF» يعرض المحضر كما سيُطبع بقالب الجامعة."
          previewLabel="معاينة PDF" preview={onPreparePreview ? <MinutesPdfPreview meetingId={meeting.id} prepare={onPreparePreview} /> : undefined} placeholder="جهّز المسودة من بيانات الجلسة أو اكتب المحضر هنا..." />
        <div className="flex flex-wrap gap-2"><Button variant="secondary" type="submit" onClick={onSave} disabled={loading || plainMinutesText(text).length < 20} className="flex items-center gap-2 rounded-q-control border px-4 py-2.5 font-bold disabled:opacity-40"><PenLine size={14} />حفظ المسودة</Button><Button variant="ghost" type="submit" onClick={onSubmit} disabled={loading || !minutes?.id || plainMinutesText(text).length < 20 || staleDecisions.length > 0} className="flex items-center gap-2 rounded-q-control px-5 py-2.5 font-bold disabled:opacity-40"><Send size={14} />تثبيت النسخة وإرسالها لجميع الحاضرين</Button></div>
        {minutes?.content_draft?.trim() && <a href={`/api/admin/meetings/${meeting.id}/minutes/word?draft=${encodeURIComponent(minutes.updated_at ?? "latest")}`} download className="inline-flex w-fit items-center gap-2 text-q-caption font-bold text-q-link hover:text-q-primary"><Download size={14} />تنزيل المسودة المحفوظة بصيغة Word للتنسيق فيه</a>}
        {saveStatus}
        {staleDecisions.length > 0 && <StaleDecisionsPanel decisions={staleDecisions} all={minutes?.decisions ?? []} text={text} canReword={Boolean(minutes?.viewer_can_edit_decisions && onAdoptDecisionWording)} busy={loading} onAdopt={onAdoptDecisionWording} />}
      </> : <article className="rounded-q-control border border-q-border bg-q-bg"><div className="border-b border-q-border px-5 py-4"><h4 className="text-q-caption font-bold text-q-text">النص النهائي للمحضر</h4><p className="mt-1 text-q-caption text-q-text-2">كل توقيع أدناه مرتبط ببصمة هذه النسخة تحديدًا.</p></div><div className="p-5 text-q-body leading-8 text-q-text sm:p-7">{final ? <InstructionContent value={final} /> : "لم تُجهز نسخة المحضر بعد."}</div></article>}

      {!!approvals.length && <div><div className="mb-3 flex items-center justify-between"><h4 className="text-q-caption font-bold text-q-text">مصادقات الحاضرين</h4><span className="text-q-caption font-bold text-q-text-2">{myApproval ? "بطاقتك مميزة، ولا يمكنك التوقيع عن حاضر آخر" : "متابعة حالة توقيعات الحاضرين"}</span></div><div className="grid gap-3 md:grid-cols-2">{[...approvals].sort((a, b) => Number(Boolean(b.can_respond)) - Number(Boolean(a.can_respond))).map((approval) => <ApprovalCard key={approval.id} approval={approval} afterChairApproval={approvedByChair} myReturnPending={returnRequests.some((request) => request.is_mine && request.status === "pending")} onSign={() => openSigning(approval)} onReturn={() => { setReturning(approval); setReturnReason(""); setDialogError(null); }} />)}</div></div>}
      {offer && <div className="rounded-q-control border border-q-border bg-q-surface-2 p-4">
        {offerState.done ? <InlineMessage tone="success">{offer.replaces ? "تم تحديث توقيعك المحفوظ." : "تم حفظ توقيعك. ستجده في المرة القادمة بزر «استخدام توقيعي المحفوظ»."}</InlineMessage> : <>
          <p className="text-q-ui text-q-text">{offer.replaces ? "وقّعت برسم يختلف عن توقيعك المحفوظ. هل تريد تحديث المحفوظ بهذا التوقيع؟" : "هل تريد حفظ هذا التوقيع لاستخدامه لاحقاً بنقرة واحدة؟"}</p>
          <div className="mt-3 flex flex-wrap gap-2"><Button onClick={() => void keepSignature()} pending={offerState.pending} pendingLabel="جارٍ الحفظ…">{offer.replaces ? "تحديث توقيعي المحفوظ" : "حفظ هذا التوقيع"}</Button><Button variant="ghost" disabled={offerState.pending} onClick={() => setOffer(null)}>ليس الآن</Button></div>
          {offerState.error && <InlineMessage tone="error" className="mt-3">{offerState.error}</InlineMessage>}
        </>}
      </div>}
      {minutes?.status === "approved" && <CompletionPanel meeting={meeting} minutes={minutes} />}
      {minutes?.status === "approved" && <AssignmentReleasePanel meetingId={meeting.id} />}
      {minutes?.status === "approved" && ["closed", "archived"].includes(meeting.status) && <MinutesAmendmentsPanel meetingId={meeting.id} onApplied={() => onAmendmentApplied?.()} />}
    </div>}

    {signing && <Dialog title="التوقيع على المحضر النهائي" onClose={() => setSigning(null)} closeDisabled={loading}>
      <p className="mb-4 text-q-caption leading-6 text-q-text-2">بتوقيعك تؤكد أنك راجعت النسخة النهائية المعروضة وأن التوقيع يخص هذه النسخة فقط.</p>
      {saved !== null && typeof saved === "object" && saved.has_signature && saved.strokes && <div className="mb-3 flex flex-wrap items-center gap-2">
        <Button variant="secondary" disabled={loading} onClick={() => { setSignature(saved.strokes ?? []); setSignatureError(null); }}><FileSignature size={15} />استخدام توقيعي المحفوظ</Button>
        <span className="text-q-caption text-q-text-2">يوضع في المربع لتراه، ثم تصادق بزر «توقيع ومصادقة».</span>
      </div>}
      {saved === "loading" && <p className="mb-3 text-q-caption text-q-text-2" role="status">جارٍ تحميل توقيعك المحفوظ…</p>}
      {saved === "unavailable" && <InlineMessage tone="info" className="mb-3">تعذر تحميل توقيعك المحفوظ. يمكنك رسم توقيعك في المربع.</InlineMessage>}
      <SignaturePad value={signature} onChange={(value) => { setSignature(value); setSignatureError(null); }} disabled={loading} />
      {signatureError && <InlineMessage tone="error" className="mt-3">{signatureError}</InlineMessage>}
      <div className="mt-4 flex gap-2"><Button variant="success" onClick={() => void sign(signing)} disabled={signature.length === 0} pending={loading} pendingLabel="جارٍ التوقيع…">توقيع ومصادقة</Button><Button variant="secondary" disabled={loading || signature.length === 0} onClick={() => { setSignature([]); setSignatureError(null); }}><RotateCcw size={13} />مسح</Button></div>
      {signature.length === 0 && <p className="mt-2 text-q-caption text-q-text-3">ارسم توقيعك أو استخدم المحفوظ لتفعيل المصادقة.</p>}
    </Dialog>}
    {approvingEarly && early && <Dialog title="اعتماد المحضر قبل اكتمال التوقيعات" onClose={() => setApprovingEarly(false)} closeDisabled={loading}>
      <p className="mb-3 text-q-caption leading-6 text-q-text-2">وقّع {early.signed} من {early.total} حاضراً. باعتمادك يُقفل المحضر ويُغلق الاجتماع وتُعتمد قراراته، ولا يمكن التراجع عن ذلك. من لم يوقّع يُسجَّل في المحضر «لم يوقّع حتى تاريخ الاعتماد» ويبقى له أن يوقّع لاحقاً.</p>
      <TextArea label="سبب الاعتماد قبل اكتمال التوقيعات" autoFocus value={earlyReason} maxLength={2000} disabled={loading} onChange={(event) => setEarlyReason(event.target.value)} placeholder="مثال: تعذّر توقيع بعض الأعضاء لسفرهم والقرارات مطلوبة للتنفيذ..." hint="خمسة أحرف على الأقل. يُحفظ السبب في المحضر وسجل التدقيق." />
      {dialogError && <InlineMessage tone="error" className="mt-3">{dialogError}</InlineMessage>}
      <div className="mt-4 flex flex-wrap gap-2"><Button variant="primary" onClick={() => void runDialog(() => onApproveEarly(earlyReason.trim()), () => setApprovingEarly(false))} disabled={earlyReason.trim().length < 5} pending={loading} pendingLabel="جارٍ الاعتماد…">اعتماد المحضر وإغلاق الاجتماع</Button><Button variant="ghost" disabled={loading} onClick={() => setApprovingEarly(false)}>إلغاء</Button></div>
      {earlyReason.trim().length < 5 && <p className="mt-2 text-q-caption text-q-text-3">اكتب السبب لتفعيل الاعتماد.</p>}
    </Dialog>}
    {cancelling && <Dialog title="سحب طلب الإعادة" onClose={() => setCancelling(null)} closeDisabled={loading}>
      <p className="mb-3 text-q-caption leading-6 text-q-text-2">يُسحب طلبك ولا ينظر فيه رئيس المجلس، ويُبلَّغ بذلك. يبقى المحضر والتوقيعات كما هي، ويمكنك تقديم طلب جديد ما دام المحضر بانتظار التوقيعات.</p>
      {dialogError && <InlineMessage tone="error" className="mt-3">{dialogError}</InlineMessage>}
      <div className="mt-4 flex flex-wrap gap-2"><Button variant="primary" onClick={() => void runDialog(() => onCancelReturn(cancelling), () => setCancelling(null))} pending={loading} pendingLabel="جارٍ السحب…">سحب طلبي</Button><Button variant="ghost" disabled={loading} onClick={() => setCancelling(null)}>إبقاء الطلب</Button></div>
    </Dialog>}
    {returning && <Dialog title="طلب إعادة المحضر" onClose={() => setReturning(null)} closeDisabled={loading}>
      <p className="mb-3 text-q-caption leading-6 text-q-text-2">يصل طلبك وسببه إلى رئيس المجلس. لا يتغير المحضر ولا التوقيعات حتى يوافق، وإن وافق عاد المحضر للتعديل ووقّع الجميع النسخة المعدلة.</p>
      <TextArea label="سبب الإعادة" autoFocus value={returnReason} maxLength={2000} disabled={loading} onChange={(event) => setReturnReason(event.target.value)} placeholder="اذكر ما يلزم تصحيحه أو استكماله في المحضر..." hint="خمسة أحرف على الأقل." />
      {dialogError && <InlineMessage tone="error" className="mt-3">{dialogError}</InlineMessage>}
      <div className="mt-4 flex gap-2"><Button variant="danger" onClick={() => void runDialog(() => onReturn(returning, returnReason.trim()), () => setReturning(null))} disabled={returnReason.trim().length < 5} pending={loading} pendingLabel="جارٍ الإرسال…">إرسال الطلب لرئيس المجلس</Button></div>
    </Dialog>}
    {deciding && <Dialog title={deciding.decision === "accept" ? "قبول طلب الإعادة" : "رفض طلب الإعادة"} onClose={() => setDeciding(null)} closeDisabled={loading}>
      <p className="mb-3 text-q-caption leading-6 text-q-text-2"><strong className="text-q-text">{deciding.request.requested_by_name_ar ?? "عضو"}:</strong> {deciding.request.reason}</p>
      <p className="mb-3 text-q-caption leading-6 text-q-text-2">{deciding.decision === "accept" ? "يعود المحضر للمقرر للتعديل. تُحفظ التوقيعات الحالية مع هذه النسخة، ويوقّع جميع الحاضرين النسخة المعدلة." : "يبقى المحضر كما هو للتوقيع، ويصل سبب الرفض إلى صاحب الطلب."}</p>
      <TextArea label={deciding.decision === "accept" ? "ملاحظة لصاحب الطلب (اختيارية)" : "سبب الرفض"} autoFocus value={decisionNote} maxLength={2000} disabled={loading} onChange={(event) => setDecisionNote(event.target.value)} hint={deciding.decision === "reject" ? "خمسة أحرف على الأقل." : undefined} />
      {dialogError && <InlineMessage tone="error" className="mt-3">{dialogError}</InlineMessage>}
      <div className="mt-4 flex gap-2"><Button variant={deciding.decision === "accept" ? "primary" : "danger"} onClick={() => void runDialog(() => onDecideReturn(deciding.request, deciding.decision, decisionNote.trim()), () => setDeciding(null))} disabled={decisionNoteShort} pending={loading} pendingLabel="جارٍ الحفظ…">{deciding.decision === "accept" ? "قبول وإعادة المحضر للتعديل" : "رفض الطلب"}</Button></div>
    </Dialog>}
    {confirmingGenerate && <Dialog title="إعادة تجهيز المسودة" onClose={() => setConfirmingGenerate(false)} closeDisabled={loading}>
      <p className="text-q-caption leading-6 text-q-text-2">تُكتب المسودة من جديد من بيانات الجلسة، فيُستبدل النص الحالي بكل ما أُدخل عليه من تعديلات وتنسيق. إن كانت تعديلاتك على صياغة القرارات، فاعتمدها من تنبيه القرارات أسفل المحرر بدل إعادة التجهيز.</p>
      <div className="mt-4 flex gap-2"><Button variant="danger" onClick={() => { setConfirmingGenerate(false); onGenerate(); }} disabled={loading}>استبدال النص الحالي</Button><Button variant="secondary" onClick={() => setConfirmingGenerate(false)}>إبقاء النص الحالي</Button></div>
    </Dialog>}
    {withdrawing && <Dialog title="سحب المحضر للتعديل" onClose={() => setWithdrawing(false)} closeDisabled={loading}>
      <p className="mb-3 text-q-caption leading-6 text-q-text-2">يعود المحضر مسودة قابلة للتعديل. تُحفظ التوقيعات الحالية مع هذه النسخة، ويُطلب من جميع الحاضرين توقيع النسخة المعدلة بعد إرسالها.</p>
      <TextArea label="سبب السحب" autoFocus value={withdrawReason} maxLength={2000} disabled={loading} onChange={(event) => setWithdrawReason(event.target.value)} placeholder="مثلاً: استكمال بند التعيينات" hint="خمسة أحرف على الأقل. يصل السبب إلى من وقّع." />
      {dialogError && <InlineMessage tone="error" className="mt-3">{dialogError}</InlineMessage>}
      <div className="mt-4 flex gap-2"><Button variant="danger" onClick={() => void runDialog(() => onWithdraw(withdrawReason.trim()), () => setWithdrawing(false))} disabled={withdrawReason.trim().length < 5} pending={loading} pendingLabel="جارٍ السحب…">سحب المحضر للتعديل</Button></div>
    </Dialog>}
  </section>;
}

function CompletionPanel({ meeting, minutes }: { meeting: MeetingDetail; minutes: MeetingMinutes }) {
  const pdfVersion = encodeURIComponent(minutes.final_content_hash ?? minutes.updated_at ?? meeting.updated_at ?? "latest");
  return <section className="overflow-hidden rounded-q-control border border-q-success bg-q-surface-2 ">
    <div className="flex flex-wrap items-center justify-between gap-4 p-5 sm:p-6">
      <div className="flex items-center gap-4">
        <span className="grid h-14 w-14 shrink-0 place-items-center rounded-q-control bg-q-success-soft text-q-success "><CheckCircle2 size={27} /></span>
        <div><p className="text-q-caption font-bold text-q-success">اكتملت دورة الاجتماع بنجاح</p><h4 className="mt-1 text-q-body font-bold text-q-text">اعتمد المحضر وأُغلق الاجتماع</h4><p className="mt-1 max-w-2xl text-q-caption leading-6 text-q-text-2">{minutes.approval_basis === "chair_before_all_signatures"
          ? `اعتمده رئيس المجلس${minutes.chair_approved_by_name_ar ? ` ${minutes.chair_approved_by_name_ar}` : ""} قبل اكتمال التوقيعات، وقد وقّع عند الاعتماد ${minutes.chair_approval_signed_count ?? 0} من ${minutes.chair_approval_total_count ?? 0} حاضراً. النص مقفل لا يُعدَّل، ولمن لم يوقّع أن يوقّع لاحقاً.`
          : "أصبحت هذه نسخة نهائية مقفلة. حُفظت بصمتها وتوقيعات جميع الحاضرين في سجل التدقيق ولا يمكن تعديلها بعد الإغلاق."}</p>{minutes.approval_basis === "chair_before_all_signatures" && minutes.chair_approval_reason && <p className="mt-1 max-w-2xl text-q-caption leading-6 text-q-text-2"><strong>سبب الاعتماد:</strong> {minutes.chair_approval_reason}</p>}</div>
      </div>
      <span className="inline-flex items-center gap-2 rounded-full border border-q-success bg-q-surface px-4 py-2 text-q-caption font-bold text-q-success"><LockKeyhole size={14} />نسخة نهائية معتمدة</span>
    </div>
    <div className="flex flex-wrap items-center gap-2 border-t border-q-success bg-q-surface/70 p-4 sm:px-6">
      <a href={`/api/admin/meetings/${meeting.id}/minutes/pdf?v=${pdfVersion}`} download className="inline-flex items-center gap-2 rounded-q-control bg-q-primary px-4 py-2.5 text-q-caption font-bold text-q-on-primary transition hover:bg-q-primary"><Download size={14} />تنزيل المحضر الرسمي PDF</a>
      <a href={`/api/admin/meetings/${meeting.id}/minutes/word?v=${pdfVersion}`} download className="inline-flex items-center gap-2 rounded-q-control border border-q-border bg-q-surface px-4 py-2.5 text-q-caption font-bold text-q-link transition hover:text-q-primary"><Download size={14} />تنزيل نسخة Word قابلة للتحرير</a>
      <Link href="/admin/meetings" className="inline-flex items-center gap-2 rounded-q-control border border-q-border bg-q-surface px-4 py-2.5 text-q-caption font-bold text-q-link transition hover:text-q-primary"><ArrowLeft size={14} />العودة إلى سجل الاجتماعات</Link>
    </div>
  </section>;
}

function ApprovalCard({ approval, afterChairApproval, myReturnPending, onSign, onReturn }: { approval: MinuteApproval; afterChairApproval: boolean; myReturnPending: boolean; onSign: () => void; onReturn: () => void }) {
  const approved = approval.approval_status === "approved";
  return <div className={`rounded-q-control border p-4 ${approval.can_respond ? "border-q-primary bg-q-surface-2/60 ring-2 ring-q-primary" : approved ? "border-q-success bg-q-surface-2/60" : "border-q-border bg-q-surface"}`}><div className="flex items-center gap-3"><span className={`grid h-10 w-10 place-items-center rounded-q-control text-q-ui font-bold ${approved ? "bg-q-success-soft text-q-success" : "bg-q-surface-2 text-q-primary"}`}>{approved ? <CheckCircle2 size={18} /> : (approval.name_ar?.trim()[0] ?? "ع")}</span><div className="min-w-0 flex-1"><h5 className="truncate text-q-caption font-bold text-q-text">{approval.name_ar ?? "عضو حاضر"}{approval.can_respond ? " · توقيعك" : ""}</h5><p className="mt-1 text-q-caption text-q-text-2">{approved ? `تم التوقيع ${formatDate(approval.signed_at)}` : afterChairApproval ? "لم يوقّع حتى تاريخ الاعتماد" : "بانتظار التوقيع"}</p></div>{approved && <FileSignature size={18} className="text-q-success" />}</div>
    {(approval.can_respond && !approved || approval.can_request_return) && <div className="mt-3 flex gap-2">{approval.can_respond && !approved && <Button variant="success" type="button" onClick={onSign} className="flex flex-1 items-center justify-center gap-1 rounded-q-control px-3 py-2 font-bold "><PenLine size={13} />{afterChairApproval ? "توقيع المحضر المعتمد" : "فتح مربع توقيعي"}</Button>}{approval.can_request_return && <Button variant="secondary" type="button" onClick={onReturn} className="flex items-center gap-1 rounded-q-control border px-3 py-2 font-bold "><Undo2 size={13} />طلب إعادة</Button>}</div>}
    {approval.is_mine && myReturnPending && <p className="mt-3 text-q-caption font-bold text-q-warning">طلبك لإعادة المحضر قيد نظر رئيس المجلس.</p>}
  </div>;
}

const RETURN_STATUS: Record<MinuteReturnRequest["status"], { label: string; tone: "warning" | "success" | "danger" | "neutral" }> = {
  pending: { label: "قيد نظر رئيس المجلس", tone: "warning" },
  accepted: { label: "قُبل وأُعيد المحضر", tone: "success" },
  rejected: { label: "رُفض", tone: "danger" },
  superseded: { label: "انتهى بسحب المحضر", tone: "neutral" },
  cancelled: { label: "سحبه مقدّمه", tone: "neutral" },
};

function ReturnRequestsPanel({ requests, canWithdraw, busy, onDecide, onWithdraw, onCancel }: {
  requests: MinuteReturnRequest[]; canWithdraw: boolean; busy: boolean;
  onDecide: (request: MinuteReturnRequest, decision: ReturnDecision) => void; onWithdraw: () => void; onCancel: (request: MinuteReturnRequest) => void;
}) {
  return <section aria-labelledby="minutes-return-requests" className="rounded-q-control border border-q-border bg-q-surface p-4">
    <div className="flex flex-wrap items-center justify-between gap-3">
      <div><h4 id="minutes-return-requests" className="text-q-caption font-bold text-q-text">طلبات إعادة المحضر</h4><p className="mt-1 text-q-caption text-q-text-2">{requests.length ? "يقرر رئيس المجلس كل طلب بالقبول أو الرفض." : "لا توجد طلبات إعادة."}</p></div>
      {canWithdraw && <Button variant="secondary" onClick={onWithdraw} disabled={busy} className="flex items-center gap-1.5"><Undo2 size={14} />سحب المحضر للتعديل</Button>}
    </div>
    {requests.length > 0 && <ul className="mt-3 space-y-2">{requests.map((request) => { const status = RETURN_STATUS[request.status]; return <li key={request.id} className="rounded-q-control border border-q-border bg-q-bg p-3">
      <div className="flex flex-wrap items-center justify-between gap-2"><p className="text-q-caption font-bold text-q-text">{request.is_mine ? "طلبك" : request.requested_by_name_ar ?? "عضو"} <span className="font-normal text-q-text-2">· {formatDate(request.created_at)}</span></p><Badge tone={status.tone}>{status.label}</Badge></div>
      <p className="mt-2 whitespace-pre-line text-q-caption leading-6 text-q-text">{request.reason}</p>
      {request.decision_note && <p className="mt-2 text-q-caption leading-6 text-q-text-2"><strong>{request.status === "rejected" ? "سبب الرفض" : "ملاحظة الرئيس"}:</strong> {request.decision_note}</p>}
      {request.can_decide && <div className="mt-3 flex flex-wrap gap-2"><Button variant="primary" onClick={() => onDecide(request, "accept")} disabled={busy}>قبول وإعادة المحضر</Button><Button variant="secondary" onClick={() => onDecide(request, "reject")} disabled={busy}>رفض</Button></div>}
      {request.can_cancel && <div className="mt-3"><Button variant="secondary" onClick={() => onCancel(request)} disabled={busy}>سحب طلبي</Button></div>}
    </li>; })}</ul>}
  </section>;
}

/** The council chair's power to approve the minutes before every attendee has signed, with each unmet condition named. */
function EarlyApprovalPanel({ early, busy, onApprove }: { early: MinutesEarlyApproval; busy: boolean; onApprove: () => void }) {
  const conditions: Array<{ met: boolean; label: string }> = [
    { met: early.viewer_signed, label: early.viewer_signed ? "وقّعتَ المحضر" : "وقّع المحضر أولاً" },
    { met: early.rapporteur_signed && early.leaders_pending === 0, label: early.rapporteur_signed && early.leaders_pending === 0 ? "وقّع مقرر المجلس" : "لم يوقّع مقرر المجلس بعد" },
    { met: early.signed >= early.needed, label: `وقّع ${early.signed} من ${early.total} حاضراً، واللازم ${early.needed} على الأقل` },
    { met: early.pending_returns === 0, label: early.pending_returns === 0 ? "لا طلب إعادة قيد النظر" : "ابتّ في طلب الإعادة المعلّق أولاً" },
  ];
  return <section aria-labelledby="minutes-early-approval" className="rounded-q-control border border-q-border bg-q-surface p-4">
    <div className="flex flex-wrap items-start justify-between gap-3">
      <div className="min-w-0"><h4 id="minutes-early-approval" className="text-q-caption font-bold text-q-text">اعتماد المحضر قبل اكتمال التوقيعات</h4><p className="mt-1 text-q-caption leading-6 text-q-text-2">صلاحية رئيس المجلس حين يتأخر بعض الحاضرين عن التوقيع. يُغلق الاجتماع وتُعتمد قراراته، ويبقى لمن لم يوقّع أن يوقّع لاحقاً.</p></div>
      <Button variant="primary" onClick={onApprove} disabled={busy || !early.can_approve} className="flex items-center gap-1.5"><ShieldCheck size={14} />اعتماد المحضر الآن</Button>
    </div>
    <ul className="mt-3 grid gap-1.5 sm:grid-cols-2">{conditions.map((condition) => <li key={condition.label} className={`flex items-center gap-2 text-q-caption ${condition.met ? "text-q-success" : "font-bold text-q-warning"}`}>{condition.met ? <CheckCircle2 size={14} aria-hidden /> : <LockKeyhole size={14} aria-hidden />}<span>{condition.met ? "تحقق: " : "لم يتحقق: "}{condition.label}</span></li>)}</ul>
  </section>;
}

function StatusBadge({ status }: { status: string }) { const value=status==="approved"?["معتمد","bg-q-success-soft text-q-success"]:status==="ready_for_approval"?["بانتظار توقيعات الحاضرين","bg-q-warning-soft text-q-warning"]:["مسودة قابلة للتحرير","bg-q-surface-2 text-q-link"]; return <span className={`rounded-full px-3 py-1.5 text-q-caption font-bold ${value[1]}`}>{value[0]}</span>; }
function formatDate(value?: string | null) { return value ? new Intl.DateTimeFormat("ar-SA-u-nu-latn",{dateStyle:"medium",timeStyle:"short"}).format(new Date(value)) : ""; }

/**
 * Decisions whose recorded text the minutes no longer carry, because the wording was improved in the minutes or
 * the record was edited after the draft. The chair and rapporteur adopt the minutes wording as the decision text
 * here; nobody has to regenerate the draft and lose their edits.
 */
function StaleDecisionsPanel({ decisions, all, text, canReword, busy, onAdopt }: {
  decisions: MinutesDecision[]; all: MinutesDecision[]; text: string; canReword: boolean; busy: boolean;
  onAdopt?: (decision: MinutesDecision, wording: string) => Promise<void>;
}) {
  return <section aria-label="قرارات تختلف صياغتها في المحضر" className="space-y-3 rounded-q-control border border-q-warning bg-q-warning-soft p-4">
    <div>
      <h4 className="text-q-ui font-bold text-q-text">{decisions.length === 1 ? "قرار تختلف صياغته في المحضر عن نصه المسجّل" : `${decisions.length.toLocaleString("ar-SA-u-nu-latn")} قرارات تختلف صياغتها في المحضر عن نصوصها المسجّلة`}</h4>
      <p className="mt-1 text-q-caption leading-6 text-q-text-2">{canReword
        ? "يُرسل المحضر حين يطابق نصُّ كل قرار ما في المحضر. اعتمد صياغة المحضر نصاً للقرار، فيُحدَّث سجل القرار ويبقى المحضر كما حرّرته."
        : "يُرسل المحضر حين يطابق نصُّ كل قرار ما في المحضر. اعتماد صياغة المحضر نصاً للقرار من اختصاص رئيس المجلس أو مقرره؛ أو أعد كتابة القرار في المحضر بنصه المسجّل ثم احفظ."}</p>
    </div>
    {decisions.map((decision) => <StaleDecisionRow key={decision.id} decision={decision} all={all} text={text} canReword={canReword} busy={busy} onAdopt={onAdopt} />)}
  </section>;
}

function StaleDecisionRow({ decision, all, text, canReword, busy, onAdopt }: {
  decision: MinutesDecision; all: MinutesDecision[]; text: string; canReword: boolean; busy: boolean;
  onAdopt?: (decision: MinutesDecision, wording: string) => Promise<void>;
}) {
  const found = minutesWordingFor(text, decision, all);
  const [wording, setWording] = useState(found ?? "");
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const inMinutes = wording.trim().length >= 10 && plainMinutesText(text).includes(plainMinutesText(wording));
  async function adopt() {
    if (!onAdopt || pending || !inMinutes) return;
    setPending(true); setError(null);
    try { await onAdopt(decision, wording.trim()); }
    catch (cause) { setError(cause instanceof Error ? cause.message : "تعذر اعتماد الصياغة. أعد المحاولة."); }
    finally { setPending(false); }
  }
  return <article className="rounded-q-control border border-q-border bg-q-surface p-4">
    <div className="flex flex-wrap items-center gap-2"><Badge tone="warning">{decision.decision_no}</Badge><span className="text-q-caption font-bold text-q-text-2">النص المسجّل حالياً</span></div>
    <p className="mt-2 whitespace-pre-line text-q-caption leading-6 text-q-text-2">{decision.decision_text}</p>
    {canReword ? <>
      <div className="mt-3"><TextArea label="صياغته في المحضر، وهي التي ستُعتمد" value={wording} rows={Math.min(8, Math.max(3, wording.split("\n").length + 1))} disabled={pending || busy}
        onChange={(event) => { setWording(event.target.value); setError(null); }}
        hint={found ? "قرأها النظام من المحضر. راجعها، واحذف منها ما ليس من نص القرار." : "لم يجد النظام القرار في المحضر. انسخ صياغته من المحرر والصقها هنا."} /></div>
      {!inMinutes && wording.trim().length > 0 && <InlineMessage tone="warning" className="mt-2">هذه الصياغة ليست في نص المحضر كما هو؛ عدّلها لتطابقه حرفياً، أو عدّل المحضر ثم احفظه.</InlineMessage>}
      {error && <InlineMessage tone="error" className="mt-2">{error}</InlineMessage>}
      <div className="mt-3"><Button variant="primary" onClick={() => void adopt()} disabled={!inMinutes || busy} pending={pending} pendingLabel="جارٍ الاعتماد…">اعتماد صياغة المحضر نصاً للقرار</Button></div>
    </> : null}
  </article>;
}
