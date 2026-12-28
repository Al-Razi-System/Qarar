"use client";

import { useState, type ReactNode } from "react";
import { CircleCheck, ListChecks } from "lucide-react";
import { Button } from "@/shared/ui/button";
import { Dialog } from "@/shared/ui/dialog";
import { OverflowMenu } from "@/shared/ui/overflow-menu";
import { cn } from "@/shared/lib/utils";
import type { ChairAction } from "../../model/agenda-flow";
import type { AgendaDiscussionItem } from "../../model/live-meeting";

type Props = {
  item: AgendaDiscussionItem | null;
  actions: ChairAction[];
  /** What happened last on this item when there is nothing left to do on it. */
  note: string | null;
  busy: boolean;
  /** Everything that still stops the session from ending; empty when it can end. */
  blockers: string[];
  onAction: (action: ChairAction) => void;
  onComplete: () => void;
  pinned?: boolean;
  decisionTools?: ReactNode;
  /** How many agenda items the council has settled, out of all of them. */
  progress?: { done: number; total: number };
};

/** «البند 1 «العنوان»: حفظ الملخص.» becomes «البند 1: حفظ الملخص.»; the full text stays in the list and the tooltip. */
function shortBlocker(text: string) {
  return text.replace(/^(البند \d+) «[^»]*»:/, "$1:");
}

/**
 * The chair's control dock under the council table. Its main button is always
 * the next step of the item on screen; a step the server would reject is
 * disabled with the reason written beside it. What still stops the session
 * from ending is one click away instead of a list on the screen.
 */
export function ControlDock({ item, actions, note, busy, blockers, onAction, onComplete, pinned = false, decisionTools, progress }: Props) {
  const [showBlockers, setShowBlockers] = useState(false);
  const reason = actions.find((action) => action.disabledReason)?.disabledReason ?? null;
  const primary = actions[0];
  // The consensus is a peer of the vote, not a hidden alternative: both stay on screen for the chair.
  const consensus = actions.find((action) => action.kind === "declare_unanimous" || action.kind === "close_round_early");
  const menuActions = actions.slice(1).filter((action) => action !== consensus);
  const status = busy ? <span role="status" className="font-bold text-q-text-2">جارٍ التنفيذ…</span>
    : reason ? <span className="font-bold text-q-warning">{reason}</span>
    : note ? <span className="inline-flex items-start gap-1.5 text-q-text-2"><CircleCheck size={16} aria-hidden="true" className="mt-0.5 shrink-0 text-q-success" /><span>{note}</span></span> : null;
  return (
    <section
      aria-label="شريط التحكم في الاجتماع"
      className={cn(
        "bottom-3 z-30 flex min-w-0 shrink-0 flex-col gap-2 rounded-q-card border border-q-border bg-q-surface p-2 font-sans text-q-text shadow-xl sm:gap-3 sm:p-3 @3xl/room:static @3xl/room:shadow-sm @2xl:flex-row @2xl:items-stretch",
        pinned ? "fixed inset-x-3" : "sticky",
      )}
    >
      <div className="flex min-w-0 flex-1 flex-col justify-center gap-1.5">
        {item && <p className="m-0 text-q-caption font-bold text-q-text-2">الخطوة التالية في البند {item.agenda_order}</p>}
        <div className="flex flex-wrap items-center gap-2 max-sm:[&_button]:px-3">
          {primary && (
            <Button size="lg" className="max-w-full whitespace-normal text-start" disabled={busy || Boolean(primary.disabledReason)} onClick={() => onAction(primary)}>
              {primary.label}
            </Button>
          )}
          {consensus && primary !== consensus && (
            <Button size="lg" variant="secondary" className="max-w-full whitespace-normal text-start" disabled={busy || Boolean(consensus.disabledReason)} onClick={() => onAction(consensus)}>
              {consensus.label}
            </Button>
          )}
          {menuActions.length > 0 && (
            <OverflowMenu
              label="خيارات أخرى للبند"
              disabled={busy}
              align="start"
              side="top"
              items={menuActions.map((action) => ({ key: action.kind, label: action.label, hint: action.disabledReason, disabled: Boolean(action.disabledReason), onSelect: () => onAction(action) }))}
            />
          )}
          {decisionTools}
        </div>
        {status && <p className="m-0 max-w-prose text-q-caption leading-6">{status}</p>}
      </div>
      <div className="flex min-w-0 flex-row flex-wrap items-center gap-x-3 gap-y-2 border-t border-q-border pt-2 sm:pt-3 @2xl:w-64 @2xl:shrink-0 @2xl:flex-col @2xl:flex-nowrap @2xl:items-stretch @2xl:justify-center @2xl:border-s @2xl:border-t-0 @2xl:ps-4 @2xl:pt-0">
        {progress && progress.total > 0 && (
          <div className="hidden min-w-28 flex-1 flex-col gap-1 sm:flex @2xl:flex-none">
            <p className="m-0 flex items-center justify-between gap-2 text-q-caption text-q-text-2">
              <span>البنود المحسومة</span>
              <span className="font-bold text-q-text"><span dir="ltr">{progress.done}</span> من <span dir="ltr">{progress.total}</span></span>
            </p>
            <span aria-hidden="true" className="h-1.5 overflow-hidden rounded-full bg-q-neutral-soft">
              <span className="block h-full rounded-full bg-q-success transition-[width]" style={{ width: `${Math.round((progress.done / progress.total) * 100)}%` }} />
            </span>
          </div>
        )}
        {blockers.length === 0
          ? <Button className="max-w-full whitespace-normal" variant="secondary" disabled={busy} onClick={onComplete}>إنهاء الجلسة والانتقال إلى إعداد المحضر</Button>
          : (
            <>
              {(actions.length === 0 || actions[0]?.kind === "edit_decision") && (
                <p title={blockers[0]} className="m-0 flex items-start gap-2 rounded-q-control bg-q-warning-soft px-3 py-2 text-q-caption text-q-warning">
                  <ListChecks size={16} aria-hidden="true" className="mt-0.5 shrink-0" />
                  <span className="line-clamp-2 min-w-0"><strong>الخطوة المتبقية:</strong> {shortBlocker(blockers[0])}</span>
                </p>
              )}
              <Button variant="secondary" size="md" className="justify-between" onClick={() => setShowBlockers(true)}><span>ما بقي قبل الإنهاء</span><span className="grid h-6 min-w-6 place-items-center rounded-full bg-q-warning-soft px-1.5 text-q-caption font-bold text-q-warning">{blockers.length}</span></Button>
            </>
          )}
      </div>
      {showBlockers && (
        <Dialog
          title="قبل إنهاء الجلسة"
          description="تنتهي الجلسة حين يكتمل كل ما يلي."
          onClose={() => setShowBlockers(false)}
          footer={<Button variant="secondary" onClick={() => setShowBlockers(false)}>عودة</Button>}
        >
          <section role="region" aria-label="قبل إنهاء الجلسة">
            <ul className="m-0 flex list-disc flex-col gap-1 ps-5 text-q-ui text-q-text-2">{blockers.map((blocker) => <li key={blocker}>{blocker}</li>)}</ul>
          </section>
        </Dialog>
      )}
    </section>
  );
}
