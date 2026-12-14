"use client";
import { Card } from "@/shared/ui/card";


import { useEffect, useEffectEvent, useRef, useState } from "react";
import { AlertCircle, Check, CloudOff, LoaderCircle } from "lucide-react";
import { Button } from "@/shared/ui/button";
import { isConflictCode } from "@/shared/api/conflict";
import { MeetingApiError, meetingRpc } from "../api/meetings-client";
import type { MeetingDetail, MeetingMinutes, MinuteApproval, MinuteReturnRequest, SignatureStrokes } from "../model/meeting";
import { plainMinutesText, type MinutesDecision } from "../model/minutes-decisions";
import { clearLocalMinutesDraft, readLocalMinutesDraft, writeLocalMinutesDraft, type LocalMinutesDraft } from "../model/minutes-local-draft";
import { MeetingMinutesWorkspace } from "./meeting-minutes-workspace";
import { MinutesPageHeader } from "./minutes-page-header";

type Notice = { kind: "success" | "error"; text: string };
/** Where the text on screen stands relative to the server. */
type Autosave =
  | { state: "idle" }
  | { state: "pending" | "saving" }
  | { state: "saved"; at: Date }
  | { state: "short" }
  | { state: "failed"; text: string }
  | { state: "conflict" };
const AUTOSAVE_DELAY_MS = 2_000;
const AUTOSAVE_RETRY_MS = 10_000;

export function MeetingClosureRoom({ meetingId }: { meetingId: string }) {
  const [meeting, setMeeting] = useState<MeetingDetail | null>(null);
  const [minutes, setMinutes] = useState<MeetingMinutes | null>(null);
  const [text, setText] = useState("");
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState<Notice | null>(null);
  const [lastUpdatedAt, setLastUpdatedAt] = useState<Date | null>(null);
  const [autosave, setAutosave] = useState<Autosave>({ state: "idle" });
  const [recovered, setRecovered] = useState<LocalMinutesDraft | null>(null);
  const dirtyRef = useRef(false);
  const textRef = useRef("");
  const minutesRef = useRef<MeetingMinutes | null>(null);
  const editableRef = useRef(false);
  const savedUpdatedAtRef = useRef<string | null>(null);
  const saveTimerRef = useRef<number | null>(null);
  const savingRef = useRef<Promise<void> | null>(null);
  const flush = useEffectEvent(() => { if (dirtyRef.current) { cancelTimer(); void autosaveNow(); } });
  const generationAttemptedRef = useRef(false);
  const refresh = useEffectEvent((silent = false, forceText = false) => load(silent, forceText));

  useEffect(() => { void refresh(false, true); }, [meetingId]);

  useEffect(() => {
    if (meeting?.status !== "waiting_for_minutes" || minutes?.id || !minutes?.viewer_can_edit || busy || generationAttemptedRef.current) return;
    generationAttemptedRef.current = true;
    void perform(
      () => meetingRpc("generate_meeting_minutes_draft", { p_meeting_id: meeting.id }),
      "جُهزت مسودة المحضر تلقائياً من بيانات الجلسة.",
    );
  }, [busy, meeting, minutes]);

  useEffect(() => {
    if (["closed", "archived"].includes(meeting?.status ?? "")) return;
    const intervalMs = meeting?.status === "waiting_for_approval" ? 3_000 : meeting?.status === "waiting_for_minutes" ? 8_000 : 15_000;
    const timer = window.setInterval(() => {
      if (document.visibilityState === "visible" && !busy) void refresh(true, false);
    }, intervalMs);
    const refreshVisible = () => {
      if (document.visibilityState === "visible" && !busy) void refresh(true, false);
    };
    window.addEventListener("focus", refreshVisible);
    document.addEventListener("visibilitychange", refreshVisible);
    return () => {
      window.clearInterval(timer);
      window.removeEventListener("focus", refreshVisible);
      document.removeEventListener("visibilitychange", refreshVisible);
    };
  }, [busy, meeting?.status]);

  useEffect(() => {
    const onHide = () => { if (document.visibilityState === "hidden") flush(); };
    const onLeave = (event: BeforeUnloadEvent) => { if (dirtyRef.current && editableRef.current) { flush(); event.preventDefault(); } };
    document.addEventListener("visibilitychange", onHide);
    window.addEventListener("pagehide", flush);
    window.addEventListener("beforeunload", onLeave);
    return () => {
      document.removeEventListener("visibilitychange", onHide);
      window.removeEventListener("pagehide", flush);
      window.removeEventListener("beforeunload", onLeave);
      cancelTimer();
    };
  }, []);

  async function load(silent = false, forceText = false) {
    if (!silent) setLoading(true);
    try {
      const [detail, minute] = await Promise.all([
        meetingRpc<MeetingDetail>("get_meeting_detail", { p_meeting_id: meetingId }),
        meetingRpc<MeetingMinutes>("get_meeting_minutes", { p_meeting_id: meetingId }),
      ]);
      setMeeting(detail);
      // An answer older than our own last save must not put the earlier text back on screen.
      const stale = !forceText && savedUpdatedAtRef.current !== null && minute?.updated_at != null
        && new Date(minute.updated_at).getTime() < new Date(savedUpdatedAtRef.current).getTime();
      if (stale) { setLastUpdatedAt(new Date()); return; }
      setMinutes(minute); minutesRef.current = minute;
      editableRef.current = detail.status === "waiting_for_minutes" && Boolean(minute?.viewer_can_edit);
      if (forceText || !dirtyRef.current || detail.status !== "waiting_for_minutes") {
        const serverText = minute?.content_final ?? minute?.content_draft ?? "";
        setText(serverText); textRef.current = serverText;
        dirtyRef.current = false;
        const local = editableRef.current ? readLocalMinutesDraft(meetingId) : null;
        if (local && local.text !== serverText && plainMinutesText(local.text).length > 0) setRecovered(local);
        else { setRecovered(null); if (local) clearLocalMinutesDraft(meetingId); }
      }
      setLastUpdatedAt(new Date());
    } catch (error) {
      if (!silent) setNotice({ kind: "error", text: messageOf(error, "تعذر تحميل مساحة المحضر.") });
    } finally { if (!silent) setLoading(false); }
  }

  function cancelTimer() {
    if (saveTimerRef.current !== null) { window.clearTimeout(saveTimerRef.current); saveTimerRef.current = null; }
  }
  function scheduleAutosave(delay: number) {
    cancelTimer();
    saveTimerRef.current = window.setTimeout(() => { saveTimerRef.current = null; void autosaveNow(); }, delay);
  }

  /** Every edit is copied to this device at once and sent to the server shortly after typing stops. */
  function changeText(value: string) {
    dirtyRef.current = true; textRef.current = value; setText(value);
    writeLocalMinutesDraft(meetingId, value);
    if (!editableRef.current) return;
    setAutosave((current) => current.state === "conflict" ? current : { state: "pending" });
    scheduleAutosave(AUTOSAVE_DELAY_MS);
  }

  function autosaveNow(): Promise<void> {
    if (savingRef.current) return savingRef.current.then(() => dirtyRef.current ? autosaveNow() : undefined);
    if (!editableRef.current || !dirtyRef.current) return Promise.resolve();
    const snapshot = textRef.current;
    if (plainMinutesText(snapshot).length < 20) { setAutosave({ state: "short" }); return Promise.resolve(); }
    setAutosave({ state: "saving" });
    const run = (async () => {
      try {
        const saved = await meetingRpc<{ id: string; status: MeetingMinutes["status"]; updated_at: string }>("save_meeting_minutes_draft",
          { p_meeting_id: meetingId, p_content: snapshot, p_expected_updated_at: minutesRef.current?.updated_at ?? null });
        savedUpdatedAtRef.current = saved.updated_at;
        const next = { ...(minutesRef.current as MeetingMinutes), id: saved.id, status: saved.status, updated_at: saved.updated_at, content_draft: snapshot };
        minutesRef.current = next; setMinutes(next);
        if (textRef.current === snapshot) { dirtyRef.current = false; clearLocalMinutesDraft(meetingId); setAutosave({ state: "saved", at: new Date() }); }
        else { setAutosave({ state: "pending" }); scheduleAutosave(AUTOSAVE_DELAY_MS); }
      } catch (error) {
        if (error instanceof MeetingApiError && (error.status === 409 || isConflictCode(error.code))) { setAutosave({ state: "conflict" }); return; }
        const expired = error instanceof MeetingApiError && error.status === 401;
        setAutosave({ state: "failed", text: expired
          ? "انتهت جلسة الدخول، ونصك محفوظ على هذا الجهاز. سجّل الدخول في تبويب آخر ثم عُد إلى هنا ليُحفظ تلقائياً."
          : `${messageOf(error, "تعذر الحفظ التلقائي.")} نصك محفوظ على هذا الجهاز وسنعيد المحاولة تلقائياً.` });
        scheduleAutosave(AUTOSAVE_RETRY_MS);
      }
    })();
    savingRef.current = run;
    return run.finally(() => { if (savingRef.current === run) savingRef.current = null; });
  }

  /** The saved copy changed elsewhere: keep what is written here and save it over the stored copy. */
  async function keepMyText() {
    try {
      const latest = await meetingRpc<MeetingMinutes>("get_meeting_minutes", { p_meeting_id: meetingId });
      minutesRef.current = latest; setMinutes(latest);
      setAutosave({ state: "pending" });
      await autosaveNow();
    } catch (error) { setAutosave({ state: "failed", text: `${messageOf(error, "تعذر الحفظ.")} نصك محفوظ على هذا الجهاز.` }); }
  }

  /** Before a manual action on the minutes, let a save in flight finish so versions do not collide. */
  async function settleAutosave() { cancelTimer(); if (savingRef.current) await savingRef.current.catch(() => undefined); }

  /** Before the PDF preview: whatever is on screen is saved, and the answer says whether it was. */
  async function prepareForPreview() {
    await settleAutosave();
    if (dirtyRef.current) await autosaveNow();
    return !dirtyRef.current;
  }

  async function perform(action: () => Promise<unknown>, success: string) {
    setBusy(true); setNotice(null);
    try {
      await settleAutosave();
      await action();
      clearLocalMinutesDraft(meetingId); savedUpdatedAtRef.current = null; setAutosave({ state: "idle" });
      await load(true, true);
      setNotice({ kind: "success", text: success });
      return true;
    } catch (error) {
      setNotice({ kind: "error", text: messageOf(error, "تعذر تنفيذ العملية.") });
      if (dirtyRef.current && editableRef.current) scheduleAutosave(AUTOSAVE_RETRY_MS);
      return false;
    } finally { setBusy(false); }
  }

  async function sign(approval: MinuteApproval, signature: SignatureStrokes) {
    setBusy(true); setNotice(null);
    try {
      await meetingRpc("sign_meeting_minutes_approval", { p_approval_id: approval.id, p_signature_strokes: signature, p_expected_updated_at: approval.updated_at });
      await load(true, true);
      setNotice({ kind: "success", text: "حُفظ توقيعك وربط ببصمة النسخة النهائية." });
    } catch (error) {
      const text = messageOf(error, "تعذر حفظ التوقيع.");
      setNotice({ kind: "error", text });
      throw new Error(text);
    } finally { setBusy(false); }
  }

  // Dialog actions: the error stays in the dialog that raised it, beside its action.
  async function dialogAction(action: () => Promise<unknown>, success: string) {
    setBusy(true); setNotice(null);
    try {
      await action();
      await load(true, true);
      setNotice({ kind: "success", text: success });
    } finally { setBusy(false); }
  }

  function requestReturn(approval: MinuteApproval, reason: string) {
    return dialogAction(() => meetingRpc("request_minutes_return_v2", { p_approval_id: approval.id, p_reason: reason, p_expected_updated_at: approval.updated_at }),
      "أُرسل طلب الإعادة إلى رئيس المجلس. يبقى المحضر للتوقيع حتى يقرر.");
  }

  function decideReturn(request: MinuteReturnRequest, decision: "accept" | "reject", note: string) {
    return dialogAction(() => meetingRpc("decide_minutes_return_request_v2", { p_request_id: request.id, p_decision: decision, p_note: note || null, p_expected_updated_at: request.updated_at }),
      decision === "accept" ? "قُبل الطلب وعاد المحضر للتعديل، وحُفظت التوقيعات السابقة مع نسختها." : "رُفض الطلب وأُبلغ صاحبه بالسبب.");
  }

  function withdrawForEdit(reason: string) {
    return dialogAction(() => meetingRpc("withdraw_minutes_for_edit_v2", { p_meeting_id: meetingId, p_reason: reason, p_expected_updated_at: minutes?.updated_at ?? null }),
      "سُحب المحضر للتعديل، وحُفظت التوقيعات السابقة مع نسختها.");
  }

  function approveEarly(reason: string) {
    return dialogAction(() => meetingRpc("approve_minutes_before_all_signatures_v2", { p_meeting_id: meetingId, p_reason: reason, p_expected_updated_at: minutes?.updated_at ?? null }),
      "اعتُمد المحضر وأُغلق الاجتماع، وأُبلغ من لم يوقّع بأن له أن يوقّع لاحقاً.");
  }

  // The decision record takes the wording written in the minutes. The editor keeps any unsaved text.
  async function adoptDecisionWording(decision: MinutesDecision, wording: string) {
    setBusy(true); setNotice(null);
    try {
      await meetingRpc("update_meeting_decision_text", { p_decision_id: decision.id, p_decision_text: wording, p_expected_updated_at: decision.updated_at ?? null });
      await load(true, false);
      setNotice({ kind: "success", text: `اعتُمدت صياغة المحضر نصاً للقرار ${decision.decision_no}.` });
    } finally { setBusy(false); }
  }

  function cancelReturn(request: MinuteReturnRequest) {
    return dialogAction(() => meetingRpc("cancel_minutes_return_request_v2", { p_request_id: request.id, p_expected_updated_at: request.updated_at }),
      "سُحب طلب الإعادة.");
  }

  if (loading && !meeting) return <div className="grid min-h-[520px] place-items-center"><div className="text-center"><LoaderCircle className="mx-auto animate-spin text-q-primary" size={34} /><p className="mt-3 text-q-caption font-bold text-q-text-3">جارٍ تجهيز مساحة المحضر...</p></div></div>;
  if (!meeting) return <Card className="rounded-q-card border border-q-danger bg-q-danger-soft p-5 text-q-ui font-bold text-q-danger">تعذر فتح الاجتماع أو أنك لا تملك صلاحية الاطلاع على محضره.</Card>;

  return <div className="space-y-5">
    <MinutesPageHeader meeting={meeting} minutes={minutes} lastUpdatedAt={lastUpdatedAt} refreshing={loading || busy} onRefresh={() => void load(false, false)} />

    {notice && <div className={`flex items-start gap-2 rounded-q-control border p-3 text-q-caption font-bold ${notice.kind === "success" ? "border-q-success bg-q-success-soft text-q-success" : "border-q-danger bg-q-danger-soft text-q-danger"}`} role="status">{notice.kind === "success" ? <Check size={15} className="mt-0.5 shrink-0" /> : <AlertCircle size={15} className="mt-0.5 shrink-0" />}{notice.text}</div>}

    {recovered && <div role="alert" className="flex flex-wrap items-center justify-between gap-3 rounded-q-control border border-q-warning bg-q-warning-soft p-3 text-q-caption text-q-text">
      <p className="font-bold">على هذا الجهاز تعديلات على المحضر لم تصل إلى الخادم (آخر كتابة {new Date(recovered.savedAt).toLocaleString("ar-SA-u-ca-gregory-nu-latn", { dateStyle: "medium", timeStyle: "short" })}). هل تريد استعادتها؟</p>
      <div className="flex flex-wrap gap-2">
        <Button variant="primary" type="button" onClick={() => { const draft = recovered; setRecovered(null); changeText(draft.text); }}>استعادة تعديلاتي</Button>
        <Button variant="secondary" type="button" onClick={() => { clearLocalMinutesDraft(meetingId); setRecovered(null); }}>تجاهلها</Button>
      </div>
    </div>}

    <MeetingMinutesWorkspace meeting={meeting} minutes={minutes} text={text} loading={loading || busy} onTextChange={changeText} onPreparePreview={prepareForPreview} onAmendmentApplied={() => void load(true, true)} saveStatus={<AutosaveStatus autosave={autosave} onKeepMine={() => void keepMyText()} onLoadSaved={() => void load(true, true)} />}
      onGenerate={() => void perform(() => meetingRpc("generate_meeting_minutes_draft", { p_meeting_id: meeting.id }), "جُهزت مسودة منظمة من بيانات الجلسة.")}
      onSave={() => void perform(() => meetingRpc("save_meeting_minutes_draft", { p_meeting_id: meeting.id, p_content: text, p_expected_updated_at: minutes?.updated_at ?? null }), "حُفظت مسودة المحضر بنجاح.")}
      onSubmit={() => void perform(() => meetingRpc("submit_meeting_minutes", { p_meeting_id: meeting.id, p_content_final: text, p_expected_updated_at: minutes?.updated_at ?? null }), "ثُبتت النسخة النهائية وأُرسلت إلى جميع الحاضرين للمصادقة.")}
      onSign={sign} onReturn={requestReturn} onDecideReturn={decideReturn} onWithdraw={withdrawForEdit} onApproveEarly={approveEarly} onCancelReturn={cancelReturn} onAdoptDecisionWording={adoptDecisionWording} />
  </div>;
}

function AutosaveStatus({ autosave, onKeepMine, onLoadSaved }: { autosave: Autosave; onKeepMine: () => void; onLoadSaved: () => void }) {
  if (autosave.state === "idle") return <p role="status" className="text-q-caption text-q-text-2">يُحفظ كل تعديل تلقائياً أثناء الكتابة.</p>;
  if (autosave.state === "pending" || autosave.state === "saving") return <p role="status" className="flex items-center gap-2 text-q-caption text-q-text-2"><LoaderCircle size={14} className="animate-spin" aria-hidden="true" />جارٍ الحفظ التلقائي…</p>;
  if (autosave.state === "saved") return <p role="status" className="flex items-center gap-2 text-q-caption font-bold text-q-success"><Check size={14} aria-hidden="true" />حُفظت التعديلات تلقائياً الساعة {autosave.at.toLocaleTimeString("ar-SA-u-nu-latn", { hour: "2-digit", minute: "2-digit" })}</p>;
  if (autosave.state === "short") return <p role="status" className="text-q-caption text-q-text-2">النص محفوظ على هذا الجهاز فقط؛ يُحفظ على الخادم حين يبلغ 20 حرفاً.</p>;
  if (autosave.state === "failed") return <p role="alert" className="flex items-start gap-2 text-q-caption font-bold text-q-danger"><CloudOff size={14} className="mt-0.5 shrink-0" aria-hidden="true" />{autosave.text}</p>;
  return <div role="alert" className="space-y-2 rounded-q-control border border-q-warning bg-q-warning-soft p-3 text-q-caption text-q-text">
    <p className="font-bold">عُدّل المحضر المحفوظ من جهاز أو مستخدم آخر، فلم يُحفظ نصك فوقه. نصك باقٍ أمامك ومحفوظ على هذا الجهاز.</p>
    <div className="flex flex-wrap gap-2"><Button variant="primary" type="button" onClick={onKeepMine}>احفظ نصي فوق النسخة المحفوظة</Button><Button variant="secondary" type="button" onClick={onLoadSaved}>اعرض النسخة المحفوظة</Button></div>
  </div>;
}

function messageOf(error: unknown, fallback: string) { return error instanceof Error ? error.message : fallback; }
