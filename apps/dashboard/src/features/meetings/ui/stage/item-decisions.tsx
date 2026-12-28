"use client";

import type { ReactNode } from "react";
import { ArrowDown, ArrowUp, ChevronDown, Trash2 } from "lucide-react";
import { Button } from "@/shared/ui/button";
import { useConfirm } from "@/shared/ui/confirm-dialog";
import type { Decision } from "../../model/live-meeting";

export type DecisionControls = {
  onEdit: (decision: Decision) => void;
  onAdd: () => void;
  onReorder: (decisionIds: string[]) => void;
  onRemove: (decision: Decision) => void;
  /** The assignments made on one decision; null while the room has none to show. */
  assignmentsOf: (decision: Decision) => ReactNode;
};

type Props = {
  /** The item's decisions in the council's order. */
  decisions: Decision[];
  /** Runs the meeting from the control dock, which already edits an only decision and adds another. */
  manager: boolean;
  presenting: boolean;
  busy: boolean;
  controls: DecisionControls;
};

/**
 * The decisions of one topic, each with its own assignments under it. A topic with one decision looks as it always
 * did; with several, each carries its place and the council's leaders edit, move and remove it here.
 */
export function ItemDecisions({ decisions, manager, presenting, busy, controls }: Props) {
  const [confirm, confirmDialog] = useConfirm();
  const several = decisions.length > 1;

  function move(index: number, by: -1 | 1) {
    const ids = decisions.map((decision) => decision.id);
    [ids[index], ids[index + by]] = [ids[index + by], ids[index]];
    controls.onReorder(ids);
  }
  async function remove(decision: Decision) {
    if (await confirm(`يُحذف القرار ${decision.decision_no} من هذا الموضوع، ولا يُعاد استخدام رقمه. هل تريد حذفه؟`, { confirmLabel: "حذف القرار", danger: true })) controls.onRemove(decision);
  }

  return <>
    {decisions.map((decision, index) => {
      const place = index + 1;
      // The chair already has the contextual action in the control dock. Keeping a
      // second identical button in the decision card made the next step ambiguous.
      const canEdit = Boolean(decision.can_edit_text) && !presenting && (several || !manager);
      const canArrange = several && Boolean(decision.can_arrange) && !presenting;
      const assignments = controls.assignmentsOf(decision);
      return (
        <div key={decision.id} className="flex min-w-0 flex-col gap-2">
          <section aria-label={several ? `القرار ${place} من ${decisions.length}` : "القرار"} className="flex flex-col gap-2 rounded-q-control border border-q-border bg-q-surface-2 p-4">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h3 className="m-0 text-q-ui font-bold">{several ? <>القرار {place} من {decisions.length} · <bdi>{decision.decision_no}</bdi></> : <>القرار {decision.decision_no}</>}</h3>
              {canEdit && <Button variant="secondary" disabled={busy} aria-label={several ? `تعديل القرار ${place}` : undefined} onClick={() => controls.onEdit(decision)}>تعديل القرار</Button>}
            </div>
            <p className="m-0 whitespace-pre-line text-q-body">{decision.decision_text}</p>
            {decision.quorum_continuation && <p className="m-0 text-q-caption font-bold text-q-warning">اتُخذ هذا القرار في اجتماع بنصاب غير مكتمل. السبب: {decision.quorum_continuation.reason}</p>}
            {canEdit && index === 0 && <p className="m-0 text-q-caption text-q-text-2">{several ? "هذه النصوص الرسمية للقرارات؛ يعدّلها الرئيس والمقرر إلى اعتماد المحضر. ملخص المناقشة مستقل عنها." : "هذا النص الرسمي للقرار؛ يعدّله الرئيس والمقرر إلى اعتماد المحضر. ملخص المناقشة مستقل عنه."}</p>}
            {canArrange && (
              <div className="flex flex-wrap items-center gap-2 border-t border-q-border pt-2">
                <Button variant="ghost" className="min-w-11 px-3" disabled={busy || index === 0} aria-label={`تقديم القرار ${place}`} title={index === 0 ? "هو الأول" : "تقديم"} onClick={() => move(index, -1)}><ArrowUp size={18} aria-hidden="true" /></Button>
                <Button variant="ghost" className="min-w-11 px-3" disabled={busy || place === decisions.length} aria-label={`تأخير القرار ${place}`} title={place === decisions.length ? "هو الأخير" : "تأخير"} onClick={() => move(index, 1)}><ArrowDown size={18} aria-hidden="true" /></Button>
                <Button variant="ghost" className="min-w-11 px-3" disabled={busy || !decision.can_remove} aria-label={`حذف القرار ${place}`} onClick={() => void remove(decision)}><Trash2 size={18} aria-hidden="true" />حذف</Button>
                {!decision.can_remove && decision.remove_blocked_reason && <span className="text-q-caption text-q-text-2">{decision.remove_blocked_reason}</span>}
              </div>
            )}
          </section>
          {assignments && (
            <details open className="group rounded-q-control border border-q-border bg-q-surface">
              <summary className="flex min-h-11 cursor-pointer list-none items-center justify-between gap-2 px-4 text-q-ui font-bold text-q-text">
                <span>{several ? `تكليفات القرار ${place}` : "التكليفات والمهام"}</span>
                <ChevronDown size={16} aria-hidden="true" className="transition-transform group-open:rotate-180" />
              </summary>
              <div className="flex flex-col gap-3 border-t border-q-border p-4">{assignments}</div>
            </details>
          )}
        </div>
      );
    })}
    {!manager && !presenting && decisions[0]?.can_arrange && <Button variant="secondary" className="self-start" disabled={busy} onClick={controls.onAdd}>إضافة قرار آخر</Button>}
    {confirmDialog}
  </>;
}
