"use client";

import { useCallback, useEffect, useState } from "react";
import { Send } from "lucide-react";
import { Button } from "@/shared/ui/button";
import { InlineMessage } from "@/shared/ui/inline-message";
import { meetingRpc } from "../api/meetings-client";

export type AssignmentRelease = {
  held_count: number;
  sent_count: number;
  minutes_approved: boolean;
  viewer_is_chair: boolean;
  can_release: boolean;
  blocked_reason: string | null;
  released_count?: number;
};

const count = (value: number) => value.toLocaleString("ar-SA-u-nu-latn");

/**
 * Assignments confirmed in the session wait for the approved minutes; the council chair then sends them to the
 * executing parties, which creates their tasks and notifies the assignees.
 */
export function AssignmentReleasePanel({ meetingId }: { meetingId: string }) {
  const [state, setState] = useState<AssignmentRelease | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [pending, setPending] = useState(false);
  const [result, setResult] = useState<{ tone: "success" | "error"; text: string } | null>(null);

  const read = useCallback(() => meetingRpc<AssignmentRelease>("get_meeting_assignment_release_v2", { p_meeting_id: meetingId }), [meetingId]);
  useEffect(() => {
    let alive = true;
    read().then((value) => { if (alive) { setState(value); setLoadError(null); } },
      (error: unknown) => { if (alive) setLoadError(error instanceof Error && error.message ? error.message : "تعذر تحميل حالة التكاليف."); });
    return () => { alive = false; };
  }, [read]);

  async function release() {
    if (pending) return;
    setPending(true); setResult(null);
    try {
      const next = await meetingRpc<AssignmentRelease>("release_meeting_assignments_v2", { p_meeting_id: meetingId });
      setState(next);
      setResult({ tone: "success", text: next.released_count
        ? `أُرسل ${count(next.released_count)} تكليفاً إلى جهات التنفيذ، ووصل كل مكلَّف إشعار بمهمته.`
        : "لا توجد تكاليف بانتظار الإرسال." });
    } catch (error) {
      setResult({ tone: "error", text: error instanceof Error && error.message ? error.message : "تعذر إرسال التكاليف. أعد المحاولة." });
    } finally { setPending(false); }
  }

  if (loadError) return <InlineMessage tone="error">{loadError}</InlineMessage>;
  if (!state || (state.held_count === 0 && state.sent_count === 0 && !result)) return null;

  return (
    <section aria-label="إرسال التكاليف لجهات التنفيذ" className="flex flex-col gap-3 rounded-q-card border border-q-border bg-q-surface p-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex flex-col gap-1">
          <h4 className="m-0 text-q-ui font-bold text-q-text">التكاليف لجهات التنفيذ</h4>
          <p className="m-0 text-q-caption text-q-text-2">
            {state.held_count > 0
              ? `${count(state.held_count)} تكليفاً معتمداً في الجلسة لم يُرسل بعد؛ لا يصل المكلَّفين شيء حتى يرسلها رئيس المجلس.`
              : `أُرسلت التكاليف كلها (${count(state.sent_count)}) إلى جهات التنفيذ.`}
          </p>
        </div>
        {state.held_count > 0 && state.viewer_is_chair && (
          <Button disabled={!state.can_release || pending} pending={pending} pendingLabel="جارٍ الإرسال…" onClick={() => void release()}>
            <Send size={16} aria-hidden="true" />إرسال التكاليف لجهات التنفيذ
          </Button>
        )}
      </div>
      {state.held_count > 0 && state.blocked_reason && <p className="m-0 text-q-caption font-bold text-q-warning">{state.blocked_reason}</p>}
      {result && <InlineMessage tone={result.tone}>{result.text}</InlineMessage>}
    </section>
  );
}
