"use client";
import { Card } from "@/shared/ui/card";


import { useEffect, useEffectEvent, useRef, useState } from "react";
import { AlertCircle, Check, LoaderCircle } from "lucide-react";
import { meetingRpc } from "../api/meetings-client";
import type { MeetingDetail, MeetingMinutes, MinuteApproval, MinuteReturnRequest, SignatureStrokes } from "../model/meeting";
import type { MinutesDecision } from "../model/minutes-decisions";
import { MeetingMinutesWorkspace } from "./meeting-minutes-workspace";
import { MinutesPageHeader } from "./minutes-page-header";

type Notice = { kind: "success" | "error"; text: string };

export function MeetingClosureRoom({ meetingId }: { meetingId: string }) {
  const [meeting, setMeeting] = useState<MeetingDetail | null>(null);
  const [minutes, setMinutes] = useState<MeetingMinutes | null>(null);
  const [text, setText] = useState("");
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState<Notice | null>(null);
  const [lastUpdatedAt, setLastUpdatedAt] = useState<Date | null>(null);
  const dirtyRef = useRef(false);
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

  async function load(silent = false, forceText = false) {
    if (!silent) setLoading(true);
    try {
      const [detail, minute] = await Promise.all([
        meetingRpc<MeetingDetail>("get_meeting_detail", { p_meeting_id: meetingId }),
        meetingRpc<MeetingMinutes>("get_meeting_minutes", { p_meeting_id: meetingId }),
      ]);
      setMeeting(detail);
      setMinutes(minute);
      if (forceText || !dirtyRef.current || detail.status !== "waiting_for_minutes") {
        setText(minute?.content_final ?? minute?.content_draft ?? "");
        dirtyRef.current = false;
      }
      setLastUpdatedAt(new Date());
    } catch (error) {
      if (!silent) setNotice({ kind: "error", text: messageOf(error, "تعذر تحميل مساحة المحضر.") });
    } finally { if (!silent) setLoading(false); }
  }

  async function perform(action: () => Promise<unknown>, success: string) {
    setBusy(true); setNotice(null);
    try {
      await action();
      await load(true, true);
      setNotice({ kind: "success", text: success });
      return true;
    } catch (error) {
      setNotice({ kind: "error", text: messageOf(error, "تعذر تنفيذ العملية.") });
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


    <MeetingMinutesWorkspace meeting={meeting} minutes={minutes} text={text} loading={loading || busy} onTextChange={(value) => { dirtyRef.current = true; setText(value); }}
      onGenerate={() => void perform(() => meetingRpc("generate_meeting_minutes_draft", { p_meeting_id: meeting.id }), "جُهزت مسودة منظمة من بيانات الجلسة.")}
      onSave={() => void perform(() => meetingRpc("save_meeting_minutes_draft", { p_meeting_id: meeting.id, p_content: text, p_expected_updated_at: minutes?.updated_at ?? null }), "حُفظت مسودة المحضر بنجاح.")}
      onSubmit={() => void perform(() => meetingRpc("submit_meeting_minutes", { p_meeting_id: meeting.id, p_content_final: text, p_expected_updated_at: minutes?.updated_at ?? null }), "ثُبتت النسخة النهائية وأُرسلت إلى جميع الحاضرين للمصادقة.")}
      onSign={sign} onReturn={requestReturn} onDecideReturn={decideReturn} onWithdraw={withdrawForEdit} onApproveEarly={approveEarly} onCancelReturn={cancelReturn} onAdoptDecisionWording={adoptDecisionWording} />
  </div>;
}

function messageOf(error: unknown, fallback: string) { return error instanceof Error ? error.message : fallback; }
