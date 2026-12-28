"use client";

import { useEffect, useEffectEvent, useRef, useState, type ReactNode } from "react";
import { cn } from "@/shared/lib/utils";
import { Card } from "@/shared/ui/card";
import { Button } from "@/shared/ui/button";
import { InlineMessage } from "@/shared/ui/inline-message";
import { activeAgendaItemId, agendaItemState, chairActions, completionBlockers, itemFlow, sortAgenda, type AgendaItemState, type ChairAction } from "../../model/agenda-flow";
import type { AgendaDiscussionItem, AssignmentUserOption, Decision, LiveMeetingSession, MeetingBroadcast, MeetingAssignment, MeetingAssignments, MeetingItemTimers, MeetingReferrals, NewAssignment, TopicGovernanceHistory, VotingRound, AssignmentPreview, AssignmentTargetSelection } from "../../model/live-meeting";
import type { MeetingTopicAttachment } from "../../model/meeting";
import { groupAgendaByDomain, type AgendaStructure } from "../../model/agenda-structure";
import { AgendaTimeline } from "./agenda-timeline";
import { BroadcastBar } from "./broadcast-bar";
import { ControlDock } from "./control-dock";
import { ItemAssignments, type AssignmentActivity } from "./item-assignments";
import { ItemTimer } from "./item-timer";
import type { UpdateDiscussion } from "./discussion-summary";
import { TopicCard, type ReferenceTab } from "./topic-card";

type Props = {
  /** The domains the agenda follows; the timeline names each domain above its first item. */
  structure?: AgendaStructure | null;
  session: LiveMeetingSession;
  agenda: AgendaDiscussionItem[];
  attachments: MeetingTopicAttachment[];
  topicHistory: Record<string, TopicGovernanceHistory>;
  rounds: VotingRound[];
  decisions: Decision[];
  busy: boolean;
  /** Presentation mode: the shared view only, with every control hidden. */
  presenting: boolean;
  /** The council table at the centre of the chair's room. */
  stage?: ReactNode | ((focusItemId: string) => ReactNode);
  /** The small table beside a member's topic. */
  compactStage?: ReactNode | ((focusItemId: string) => ReactNode);
  /** The viewer's open ballot, placed under the topic's title. */
  ballot?: ReactNode;
  /** The broadcast of the council's screens; null when it is not available. */
  broadcast?: MeetingBroadcast | null;
  /** Why the broadcast could not be changed or read, for the viewer. */
  broadcastError?: string | null;
  /** The controller chose an item or a panel. */
  onBroadcast?: (agendaItemId: string, panel: ReferenceTab) => void;
  /** The controller opened, turned or closed a file of an item. */
  onBroadcastDocument?: (attachmentId: string | null, page: number | null, agendaItemId: string) => void;
  /** Council leadership's download decision for an item, with where it stands. */
  downloads?: { pendingItemId: string | null; errorItemId: string | null; error: string | null; onChange: (agendaItemId: string, allowed: boolean, revision: number) => void };
  /** The items' discussion timers, with the server's time minus this device's. */
  timers?: { data: MeetingItemTimers | null; clockOffsetMs: number };
  /** The chair's planned duration for an item, with where it stands. */
  plannedMinutes?: { pendingItemId: string | null; errorItemId: string | null; error: string | null; onChange: (agendaItemId: string, minutes: number | null, revision: number) => void };
  onUpdateDiscussion: UpdateDiscussion;
  onRequestPostpone: (item: AgendaDiscussionItem) => void;
  /** The meeting's assignments and their actions; without them the room works as before. */
  assignments?: {
    data: MeetingAssignments | null;
    error?: string | null;
    onRetry?: () => void;
    activity: AssignmentActivity;
    onCreate: (agendaItemId: string, input: NewAssignment, decisionId: string) => Promise<boolean>;
    onSearchUsers?: (query: string) => Promise<AssignmentUserOption[]>;
    onPreview?: (agendaItemId: string, targets: AssignmentTargetSelection[]) => Promise<AssignmentPreview>;
    onConfirm: (assignment: MeetingAssignment) => void;
    onWithdraw: (assignment: MeetingAssignment) => void;
  };
  /** The meeting's referrals; without them the room works as before. */
  referrals?: MeetingReferrals | null;
  /** Given to the council's chair and rapporteur: refers the item instead of a vote. */
  onRequestReferral?: (item: AgendaDiscussionItem) => void;
  onOpenRound: (item: AgendaDiscussionItem) => void;
  /** A leader asks to settle the item by a consensus instead of a vote; a dialog collects the reason. */
  onRequestUnanimous?: (item: AgendaDiscussionItem) => void;
  /** A leader closes an open vote some members never cast. */
  onRequestEarlyClose?: (item: AgendaDiscussionItem, round: VotingRound) => void;
  /** Given to the chair and rapporteur: adds a topic raised during the meeting. */
  onAddTopic?: () => void;
  onCloseRound: (round: VotingRound) => void;
  /** `round` is the closed round of a voted item, or null for a discussion-only item. */
  onCreateDecision: (round: VotingRound | null, item: AgendaDiscussionItem) => void;
  onEditDecision: (decision: Decision, item: AgendaDiscussionItem, round: VotingRound | null) => void;
  /** The chair and the rapporteur add, order and remove the further decisions of a topic. */
  onAddDecision: (item: AgendaDiscussionItem, round: VotingRound | null) => void;
  onReorderDecisions: (item: AgendaDiscussionItem, decisionIds: string[]) => void;
  onRemoveDecision: (decision: Decision) => void;
  onComplete: () => void;
};

/**
 * The meeting itself. The chair and the rapporteur see one fixed screen in three
 * columns (agenda, council table, the item on screen); the chair steers it from
 * the dock under the table. A member follows the item the council is on: its
 * topic and ballot first, the table beside it, and no navigation of their own.
 */
export function AgendaWorkspace({ structure, session, agenda, attachments, topicHistory, rounds, decisions, busy, presenting, stage, compactStage, ballot, broadcast = null, broadcastError = null, onBroadcast, onBroadcastDocument, downloads, timers, plannedMinutes, assignments, referrals, onRequestReferral, onUpdateDiscussion, onRequestPostpone, onOpenRound, onRequestUnanimous, onRequestEarlyClose, onAddTopic, onCloseRound, onCreateDecision, onEditDecision, onAddDecision, onReorderDecisions, onRemoveDecision, onComplete }: Props) {
  const ordered = sortAgenda(agenda);
  const referred = referrals?.referrals ?? [];
  const currentId = activeAgendaItemId(session, ordered, rounds, decisions, referred);
  const [picked, setPicked] = useState<{ whileCurrent: string | null; itemId: string } | null>(null);
  const [summaryDrafts, setSummaryDrafts] = useState<Record<string, string>>({});
  /** The open assignment form: under one decision, or (from the dock, with several) with the decision still to choose. */
  const [assignmentEditor, setAssignmentEditor] = useState<{ itemId: string; decisionId: string | null } | null>(null);

  // When the council moves on (a decision saved, the next discussion started),
  // the controller's broadcast moves with it, as the chair's own pick did before.
  const lastCurrentId = useRef(currentId);
  const followCouncil = useEffectEvent((nextId: string) => {
    if (broadcast?.active && broadcast.viewer_controls && broadcast.agenda_item_id && broadcast.agenda_item_id !== nextId) {
      onBroadcast?.(nextId, "instructions");
    }
  });
  useEffect(() => {
    if (lastCurrentId.current === currentId) return;
    lastCurrentId.current = currentId;
    if (currentId) followCouncil(currentId);
  }, [currentId]);

  if (ordered.length === 0) {
    return <Card className="text-center"><h2 className="m-0 text-q-h3 font-bold">لا توجد بنود في جدول الأعمال</h2><p className="m-0 mt-1 text-q-ui text-q-text-2">تُضاف البنود من صفحة الاجتماع قبل بدء الجلسة.</p></Card>;
  }

  // A member follows the meeting; only who runs it may look at another item.
  const follower = session.viewer.mode === "member" && !session.viewer.can_manage_voting;
  // While the session runs, the broadcast decides what every screen shows; only its controller chooses.
  const live = broadcast?.active ? broadcast : null;
  const controls = Boolean(live?.viewer_controls);
  const broadcastItemId = live?.agenda_item_id && ordered.some((item) => item.id === live.agenda_item_id) ? live.agenda_item_id : null;
  const pickedId = !live && !follower && picked && picked.whileCurrent === currentId && ordered.some((item) => item.id === picked.itemId) ? picked.itemId : null;
  const selected = ordered.find((item) => item.id === (live ? broadcastItemId ?? currentId : pickedId ?? currentId)) ?? ordered[ordered.length - 1];
  const controllerName = live?.controller_role === "rapporteur" ? "مقرر المجلس" : "رئيس المجلس";
  const flows = Object.fromEntries(ordered.map((item) => [item.id, itemFlow(item, session, rounds, decisions, referred)]));
  const states: Record<string, AgendaItemState> = Object.fromEntries(ordered.map((item) => [item.id, agendaItemState(item, flows[item.id])]));
  const flow = flows[selected.id];
  const manager = session.viewer.can_manage_voting;
  const blockers = manager ? completionBlockers(session, ordered, rounds, decisions, referred) : [];
  // The chair and the rapporteur run the meeting with the same authority (owner decision,
  // 28 December 2026); the server gives the broadcast to exactly those two.
  const leads = controls;
  const nextItem = ordered.find((item) => item.agenda_order > selected.agenda_order && !["discussed", "postponed"].includes(item.agenda_status ?? "pending"));
  const { actions, note } = chairActions(selected, session, flow, { canRefer: leads && Boolean(referrals && onRequestReferral), canDeclareUnanimous: leads && Boolean(onRequestUnanimous || onRequestEarlyClose), nextItemId: nextItem?.id ?? null });

  function run(action: ChairAction) {
    if (action.kind === "start") void onUpdateDiscussion(selected, "under_discussion", selected.discussion_notes ?? null);
    else if (action.kind === "end") void onUpdateDiscussion(selected, "discussed", selected.discussion_notes ?? null);
    else if (action.kind === "postpone") onRequestPostpone(selected);
    else if (action.kind === "refer") onRequestReferral?.(selected);
    else if (action.kind === "open_round") onOpenRound(selected);
    else if (action.kind === "declare_unanimous") onRequestUnanimous?.(selected);
    else if (action.kind === "close_round" && flow.open) onCloseRound(flow.open);
    else if (action.kind === "close_round_early" && flow.open) onRequestEarlyClose?.(selected, flow.open);
    else if (action.kind === "decision") onCreateDecision(flow.closed ?? null, selected);
    else if (action.kind === "next_item" && nextItem) { if (controls && onBroadcast) onBroadcast(nextItem.id, "instructions"); else setPicked({ whileCurrent: currentId, itemId: nextItem.id }); }
    else if (action.kind === "edit_decision" && flow.decision) onEditDecision(flow.decision, selected, flow.closed);
  }

  const itemFiles = attachments.filter((attachment) => attachment.topic_id === selected.topic?.id);
  const downloadControl = downloads && itemFiles.length > 0 ? {
    allowed: itemFiles.every((file) => file.download_allowed === true),
    canChange: itemFiles.some((file) => file.viewer_can_manage_downloads === true),
    pending: downloads.pendingItemId === selected.id,
    error: downloads.errorItemId === selected.id ? downloads.error : null,
    onChange: (allowed: boolean) => downloads.onChange(selected.id, allowed, itemFiles[0]?.download_revision ?? 0),
  } : undefined;

  const selectedTimer = timers?.data?.timers.find((entry) => entry.agenda_item_id === selected.id);
  const timer = timers?.data ? <ItemTimer timer={selectedTimer} clockOffsetMs={timers.clockOffsetMs} /> : null;
  // A leader plans the duration from the item's menu, not from a field always on screen.
  const durationPlan = timers?.data && leads && plannedMinutes && !presenting ? {
    minutes: selectedTimer?.planned_minutes ?? null,
    control: {
      pending: plannedMinutes.pendingItemId === selected.id,
      error: plannedMinutes.errorItemId === selected.id ? plannedMinutes.error : null,
      onChange: (minutes: number | null) => plannedMinutes.onChange(selected.id, minutes, selectedTimer?.revision ?? 0),
    },
  } : undefined;

  const several = flow.decisions.length > 1;
  const assignmentsOf = (decision: Decision) => assignments?.error ? <InlineMessage tone="error">{assignments.error}<Button variant="secondary" onClick={assignments.onRetry}>إعادة تحميل التكليفات</Button></InlineMessage> : assignments?.data ? (
    <ItemAssignments
      key={`assignments-${decision.id}`}
      decisionId={decision.id}
      decisions={flow.decisions}
      askDecision={assignmentEditor?.decisionId === null}
      editorOpen={assignmentEditor?.itemId === selected.id && (assignmentEditor.decisionId ?? flow.decision?.id) === decision.id}
      onEditorChange={(open) => setAssignmentEditor(open ? { itemId: selected.id, decisionId: decision.id } : null)}
      addFromDock={manager && !presenting && !several}
      assignments={assignments.data.assignments.filter((row) => several ? row.decision_id === decision.id : row.agenda_item_id === selected.id)}
      viewer={assignments.data.viewer}
      options={presenting ? null : assignments.data.options}
      activity={assignments.activity}
      onCreate={(input, decisionId) => assignments.onCreate(selected.id, input, decisionId)}
      onSearchUsers={assignments.onSearchUsers}
      onPreview={assignments.onPreview ? (targets) => assignments.onPreview!(selected.id, targets) : undefined}
      onConfirm={assignments.onConfirm}
      onWithdraw={assignments.onWithdraw}
    />
  ) : assignments ? <p role="status" className="m-0 text-q-caption text-q-text-2">جارٍ تحميل التكليفات…</p> : null;
  const assignmentNeedsDecision = !flow.decision && manager && !presenting && Boolean(assignments?.data && (assignments.data.viewer.can_issue || assignments.data.viewer.can_propose));
  const decisionTools = assignmentNeedsDecision ? <div className="flex flex-wrap items-center gap-2">
    <Button variant="secondary" disabled>{assignments?.data?.viewer.can_issue ? "إضافة تكليف" : "اقتراح تكليف"}</Button>
    <span className="text-q-caption text-q-text-2">يرتبط التكليف بقرار البند؛ يُتاح بعد صياغة القرار.</span>
  </div> : flow.decision && !presenting && (assignments || flow.decision.can_arrange) ? <div className="flex flex-wrap items-center gap-2">
    {flow.decision.can_arrange && <Button variant="secondary" disabled={busy} onClick={() => onAddDecision(selected, flow.closed)}>إضافة قرار آخر</Button>}
    {!assignments ? null : assignments.error ? <><span className="text-q-caption text-q-danger">{assignments.error}</span><Button variant="secondary" onClick={assignments.onRetry}>إعادة تحميل التكليفات</Button></> : assignments.data && (assignments.data.viewer.can_issue || assignments.data.viewer.can_propose) && assignments.data.options && <Button variant="secondary" disabled={busy} onClick={() => setAssignmentEditor({ itemId: selected.id, decisionId: several ? null : flow.decision?.id ?? null })}>{assignments.data.viewer.can_issue ? "إضافة تكليف" : "اقتراح تكليف"}</Button>}
  </div> : null;

  const topic = (
    <TopicCard
      item={selected}
      total={ordered.length}
      flow={flow}
      state={states[selected.id]}
      session={session}
      attachments={itemFiles}
      history={selected.topic?.id ? topicHistory[selected.topic.id] : undefined}
      busy={busy}
      presenting={presenting}
      summaryDraft={summaryDrafts[selected.id]}
      onSummaryDraftChange={(text) => setSummaryDrafts((drafts) => ({ ...drafts, [selected.id]: text }))}
      onUpdateDiscussion={onUpdateDiscussion}
      decisionControls={{
        onEdit: (decision) => onEditDecision(decision, selected, flow.closed),
        onAdd: () => onAddDecision(selected, flow.closed),
        onReorder: (ids) => onReorderDecisions(selected, ids),
        onRemove: onRemoveDecision,
        assignmentsOf,
      }}
      ballot={ballot}
      panel={live ? live.panel : undefined}
      onPanelChange={controls && onBroadcast ? (panel) => onBroadcast(selected.id, panel) : undefined}
      panelLockedReason={live && !controls ? `يعرض ${controllerName} هذا القسم على كل الشاشات.` : null}
      document={live ? { attachmentId: live.attachment_id ?? null, page: live.page ?? 1 } : undefined}
      onDocumentChange={controls && onBroadcastDocument
        ? (attachment, page) => onBroadcastDocument(attachment?.id ?? null, page, attachment?.agenda_item_id ?? selected.id)
        : undefined}
      controllerName={controllerName}
      downloads={downloadControl}
      timer={timer}
      durationPlan={durationPlan}
    />
  );
  const domainHeadings: Record<string, string> = {};
  for (const section of groupAgendaByDomain(ordered, structure)) {
    if (section.title && section.items[0]) domainHeadings[section.items[0].id] = `${section.ordinal} ${section.title}`;
  }
  const timeline = (
    <AgendaTimeline
      items={ordered}
      headings={domainHeadings}
      onAddTopic={onAddTopic}
      states={states}
      currentId={currentId}
      selectedId={selected.id}
      onSelect={live
        ? controls && onBroadcast ? (itemId) => onBroadcast(itemId, live.panel) : undefined
        : follower ? undefined : (itemId) => setPicked({ whileCurrent: currentId, itemId })}
    />
  );
  const bar = live && !presenting
    ? <BroadcastBar broadcast={live} error={broadcastError} />
    : null;

  if (follower) {
    return (
      <div className="flex h-full min-h-0 flex-col gap-3">
        {bar && <div className="overflow-hidden rounded-q-control">{bar}</div>}
        <div className="relative grid min-h-0 items-start gap-4 lg:flex-1 lg:overflow-y-auto lg:grid-cols-[minmax(0,1fr)_minmax(18rem,22rem)]">
          <div className="min-w-0">{topic}</div>
          <aside aria-label="طاولة المجلس وجدول الأعمال" className="flex min-w-0 flex-col gap-4">
            {compactStage && (
              <Card className="flex flex-col gap-2 p-3">
                <h3 className="m-0 px-1 text-q-ui font-bold">طاولة المجلس</h3>
                {typeof compactStage === "function" ? compactStage(selected.id) : compactStage}
              </Card>
            )}
            {timeline}
          </aside>
        </div>
      </div>
    );
  }

  // The chair's cockpit. Its columns follow the room's own width, not the
  // window's, so the app's sidebar never squeezes them: the agenda becomes a
  // rail of numbers when space is short, and the table shrinks to the height
  // left above the dock instead of sliding under it.
  const settled = ordered.filter((item) => states[item.id]?.tone === "success" || item.agenda_status === "postponed").length;
  return (
    <div className="@container/room h-full min-h-0">
      <div className={cn(
        "grid gap-3 @3xl/room:h-full @3xl/room:min-h-0 @3xl/room:grid-cols-[4.5rem_minmax(0,1fr)_minmax(20rem,23rem)] @6xl/room:grid-cols-[minmax(13rem,15rem)_minmax(0,1fr)_minmax(22rem,25rem)]",
        presenting && manager && "pb-64 @3xl/room:pb-0",
      )}>
        {/* relative: hidden labels inside the list are placed within it; without it each pushed the page longer than the screen. */}
        <div className="relative order-3 min-w-0 @3xl/room:order-none @3xl/room:min-h-0 @3xl/room:overflow-y-auto">{timeline}</div>
        <div className="@container order-1 flex min-w-0 flex-col gap-3 @3xl/room:order-none @3xl/room:min-h-0">
          {/* The table keeps to its own box: on a short screen it scrolls inside it instead of running under the dock. */}
          {(bar || stage) && (
            <section aria-label="طاولة المجلس" className="flex min-w-0 flex-col overflow-hidden rounded-q-card border border-q-border bg-q-surface @3xl/room:min-h-0 @3xl/room:flex-1">
              {bar && <div className="shrink-0 border-b border-q-border">{bar}</div>}
              {stage && <div className="relative min-h-0 flex-1 overflow-y-auto">{typeof stage === "function" ? stage(selected.id) : stage}</div>}
            </section>
          )}
          {manager && <ControlDock pinned={presenting} item={selected} actions={actions} note={note} busy={busy} blockers={blockers} onAction={run} onComplete={onComplete} decisionTools={decisionTools} progress={{ done: settled, total: ordered.length }} />}
        </div>
        <div className="relative order-2 min-w-0 @3xl/room:order-none @3xl/room:min-h-0 @3xl/room:overflow-y-auto @3xl/room:overflow-x-hidden">{topic}</div>
      </div>
    </div>
  );
}
