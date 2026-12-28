import type { AgendaDiscussionItem, Decision, ItemReferral, LiveMeetingSession, VotingRound } from "./live-meeting";

export type AgendaItemFlow = {
  open: VotingRound | null;
  closed: VotingRound | null;
  /** The item's first decision: the one drafted from its outcome. */
  decision: Decision | null;
  /** Every decision of the item, in the council's order. */
  decisions: Decision[];
  /** Set when the chair referred the item to another unit instead of a vote. */
  referral: ItemReferral | null;
  /** Eligible members who have not voted in the open round, as far as the server told this viewer. */
  remainingVoters: number;
  hasVoting: boolean;
};

export type AgendaStateTone = "neutral" | "live" | "info" | "success" | "warning" | "danger";
export type AgendaItemState = { label: string; tone: AgendaStateTone };

export type ChairActionKind = "start" | "end" | "postpone" | "open_round" | "declare_unanimous" | "close_round" | "close_round_early" | "decision" | "edit_decision" | "refer" | "next_item";
export type ChairAction = {
  kind: ChairActionKind;
  label: string;
  /** Set when the server would reject the action; shown beside the disabled button. */
  disabledReason?: string;
};

export function sortAgenda(agenda: AgendaDiscussionItem[]) {
  return [...agenda].sort((a, b) => a.agenda_order - b.agenda_order);
}

export function quorumMet(session: LiveMeetingSession) {
  const quorum = session.quorum;
  return quorum?.quorum_status === "met" || (quorum?.actual_percentage ?? 0) >= (quorum?.required_percentage ?? 100);
}

export function latestClosedRound(rounds: VotingRound[], agendaItemId: string) {
  return [...rounds].reverse().find((round) => round.agenda_item_id === agendaItemId && round.status === "closed") ?? null;
}

/** Same readiness used by the finish guard: preliminary text must be saved after the result. */
export function finalSummaryReady(item: AgendaDiscussionItem, closed?: VotingRound | null, exempt = false) {
  // An item with a written decision (or one that went to another unit) carries its outcome
  // in that record; its summary is welcome but not required (decision of 9 November 2026).
  if (exempt) return true;
  if ((item.discussion_notes ?? "").trim().length < 5) return false;
  return !(closed?.closed_at && item.updated_at && Date.parse(item.updated_at) < Date.parse(closed.closed_at));
}

export function itemFlow(item: AgendaDiscussionItem, session: LiveMeetingSession, rounds: VotingRound[], decisions: Decision[], referrals: ItemReferral[] = []): AgendaItemFlow {
  const open = rounds.find((round) => round.agenda_item_id === item.id && round.status === "open")
    ?? session.open_voting_rounds.find((round) => round.agenda_item_id === item.id)
    ?? null;
  const closed = latestClosedRound(rounds, item.id);
  const itemDecisions = decisions.filter((row) => row.agenda_item_id === item.id).sort((a, b) => (a.item_order ?? 1) - (b.item_order ?? 1));
  const remainingVoters = open?.participation?.length
    ? open.participation.filter((person) => !person.has_voted).length
    : Math.max(0, (open?.eligible_voter_count ?? 0) - (open?.votes_cast_count ?? 0));
  const referral = referrals.find((row) => row.agenda_item_id === item.id) ?? null;
  return { open, closed, decision: itemDecisions[0] ?? null, decisions: itemDecisions, referral, remainingVoters, hasVoting: Boolean(item.requires_voting || open || closed) };
}

/** The item the council is on: the one under discussion or being voted, otherwise the first with work left. */
export function activeAgendaItemId(session: LiveMeetingSession, ordered: AgendaDiscussionItem[], rounds: VotingRound[], decisions: Decision[], referrals: ItemReferral[] = []) {
  const inProgress = ordered.find((item) => item.agenda_status === "under_discussion"
    || rounds.some((round) => round.agenda_item_id === item.id && round.status === "open")
    || session.open_voting_rounds.some((round) => round.agenda_item_id === item.id));
  if (inProgress) return inProgress.id;
  // Work still to run (a discussion, a vote) comes before paperwork left behind on
  // an earlier item (its summary or decision text), so ending an item's discussion
  // moves the council forward instead of back to an earlier item.
  const runs = (item: AgendaDiscussionItem) => {
    const closed = latestClosedRound(rounds, item.id);
    return !["discussed", "postponed"].includes(item.agenda_status ?? "pending")
      || (item.requires_voting && item.agenda_status !== "postponed" && !closed && !isReferred(item, referrals));
  };
  // The council stays on an item with a decision until a later item starts, so the chair can
  // add its assignments; its summary is optional and never holds the council back.
  const laterStarted = (item: AgendaDiscussionItem) => ordered.some((other) => other.agenda_order > item.agenda_order
    && ((other.agenda_status ?? "pending") !== "pending" || rounds.some((round) => round.agenda_item_id === other.id)));
  const paperwork = (item: AgendaDiscussionItem) => {
    const closed = latestClosedRound(rounds, item.id);
    const hasDecision = decisions.some((decision) => decision.agenda_item_id === item.id);
    return !finalSummaryReady(item, closed, hasDecision || isReferred(item, referrals))
      || (closed?.result === "approved" && !hasDecision)
      || (hasDecision && !laterStarted(item));
  };
  // Paperwork of the item the council has just worked on keeps the focus (its summary,
  // its decision and assignments); paperwork left on an item before it does not pull
  // the council back, and only comes up again when nothing else is left.
  const furthest = ordered.reduce((last, item, index) => (item.agenda_status ?? "pending") !== "pending" ? index : last, -1);
  const blocked = ordered.find((item, index) => runs(item) || (index >= furthest && paperwork(item))) ?? ordered.find(paperwork);
  return blocked?.id ?? null;
}

function isReferred(item: AgendaDiscussionItem, referrals: ItemReferral[]) {
  return referrals.some((row) => row.agenda_item_id === item.id);
}

export function referralNote(referral: ItemReferral) {
  const outcome = referral.status === "accepted" ? "وقبلت الإحالة" : referral.status === "rejected" ? "ورفضت الإحالة" : "بانتظار قبولها";
  return `أُحيل البند إلى ${referral.to_unit_name_ar}، ${outcome}.`;
}

export function voteResultLabel(result?: string | null) {
  if (result === "approved") return "موافقة";
  if (result === "rejected") return "رفض";
  if (result === "no_votes") return "لم يصوّت أحد";
  if (result === "cancelled") return "ملغاة";
  if (result === "tied") return "تعادل";
  return "لم تُحتسب النتيجة";
}

/** The result as the council reads it: a consensus the chair declared is named so, never shown as zero votes. */
export function voteOutcomeLabel(round: { result?: string | null; resolution_method?: string }) {
  if (round.resolution_method === "chair_unanimous" && round.result === "approved") return "موافقة بالإجماع";
  if (round.resolution_method === "chair_unanimous" && round.result === "rejected") return "رفض بالإجماع";
  return voteResultLabel(round.result);
}

type TallyRound = { result?: string | null; resolution_method?: string; unanimity_present_count?: number | null; approve_count?: number | null; reject_count?: number | null; abstain_count?: number | null };

/**
 * One line for a closed round wherever it is listed: a unanimous declaration by the chair says so and how many
 * were present (it has no individual votes, so its counts are empty), a member vote gives its three counts.
 */
export function voteTallyLabel(round: TallyRound) {
  if (round.resolution_method === "chair_unanimous") {
    const present = round.unanimity_present_count ? ` بحضور ${round.unanimity_present_count.toLocaleString("ar-SA-u-nu-latn")} عضواً` : "";
    return `${voteOutcomeLabel(round)}${present}، دون تصويت فردي`;
  }
  return `موافق ${round.approve_count ?? 0} · غير موافق ${round.reject_count ?? 0} · ممتنع ${round.abstain_count ?? 0}`;
}

export function agendaItemState(item: AgendaDiscussionItem, flow: AgendaItemFlow): AgendaItemState {
  if (flow.open) return { label: "التصويت مفتوح", tone: "info" };
  if (item.agenda_status === "under_discussion") return { label: "قيد المناقشة", tone: "live" };
  if (item.agenda_status === "postponed") return { label: "مؤجل", tone: "warning" };
  if (flow.referral) return { label: `محال إلى ${flow.referral.to_unit_name_ar}`, tone: "info" };
  if (flow.decision) return { label: "صدر القرار", tone: "success" };
  if (flow.closed?.result === "approved") return { label: "بانتظار صياغة القرار", tone: "warning" };
  if (flow.closed) return { label: `انتهى التصويت: ${voteResultLabel(flow.closed.result)}`, tone: flow.closed.result === "rejected" ? "danger" : "neutral" };
  if (item.agenda_status === "discussed") return item.requires_voting ? { label: "بانتظار التصويت", tone: "warning" } : { label: "تمت المناقشة", tone: "success" };
  return { label: "لم يبدأ", tone: "neutral" };
}

/**
 * What the chair can do next on one agenda item, in the order the meeting runs.
 * It mirrors the server rules so a button the server would reject is shown
 * disabled with the reason, never enabled.
 */
export function chairActions(
  item: AgendaDiscussionItem,
  session: LiveMeetingSession,
  flow: AgendaItemFlow,
  /** Only the council's chair and rapporteur refer an item; nobody else is offered it. */
  options: { canRefer?: boolean; /** Only the council's chair and rapporteur may declare a consensus in place of a vote. */ canDeclareUnanimous?: boolean; /** The item to move on to once this one has its decision. */ nextItemId?: string | null } = {},
): { actions: ChairAction[]; note: string | null } {
  const status = item.agenda_status ?? "pending";
  const actions: ChairAction[] = [];
  let note: string | null = null;
  const refer: ChairAction = { kind: "refer", label: "إحالة البند" };

  if (!session.meeting.attendance_locked || (!quorumMet(session) && !session.meeting.quorum_continuation)) {
    return { actions: [], note: session.meeting.attendance_locked ? "بانتظار اختيار رئيس المجلس أو مقرره: تأجيل الاجتماع أو المتابعة بنصاب غير مكتمل." : "ثبّت سجل الحضور قبل بدء المناقشة." };
  }

  if (status === "pending") actions.push({ kind: "start", label: "بدء المناقشة" });

  if (flow.referral) {
    note = referralNote(flow.referral);
  } else if (status === "under_discussion" && !flow.open && !flow.closed) {
    actions.push({ kind: "end", label: flow.hasVoting ? "إنهاء المناقشة والانتقال للتصويت" : "إنهاء المناقشة" });
    actions.push({ kind: "postpone", label: "تأجيل البند" });
    if (options.canRefer) actions.push(refer);
  } else if (flow.open) {
    actions.push({
      kind: "close_round",
      label: "إغلاق التصويت واحتساب النتيجة",
      disabledReason: flow.remainingVoters > 0 ? `بانتظار تصويت ${flow.remainingVoters} من الأعضاء المؤهلين قبل الإغلاق.` : undefined,
    });
    // Owner decision (21 December 2026): the chair may close it without the missing votes, with a reason.
    if (flow.remainingVoters > 0 && options.canDeclareUnanimous) actions.push({ kind: "close_round_early", label: "إغلاق التصويت قبل اكتمال الأصوات" });
  } else if (flow.closed?.result === "approved" && !flow.decision) {
    actions.push({ kind: "decision", label: "صياغة القرار المعتمد" });
  } else if (flow.decision) {
    if (options.nextItemId) actions.push({ kind: "next_item", label: "الانتقال إلى البند التالي" });
    // With several decisions each one is edited on its own card, so the dock never edits the wrong one.
    if (flow.decisions.length === 1 && flow.decision.can_edit_text) actions.push({ kind: "edit_decision", label: "تعديل القرار" });
    note = `${flow.decisions.length > 1 ? `عدد قرارات الموضوع: ${flow.decisions.length}.` : `${flow.decision.decision_no} · تم إنشاء القرار.`} ${nextStepAfterResult(item, flow.closed, true)}`;
  } else if (flow.closed?.result === "rejected") {
    // A rejection is a decision of the council too: it is numbered, approved with the minutes, and may carry assignments.
    actions.push({ kind: "decision", label: "صياغة قرار عدم الموافقة" });
    if (options.nextItemId) actions.push({ kind: "next_item", label: "الانتقال إلى البند التالي" });
    note = "انتهى التصويت بعدم الموافقة. صُغ القرار الآن لتضيف عليه التكليفات، وإلا أنشأه النظام بنص عام عند إنهاء الجلسة.";
  } else if (flow.closed) {
    note = `${flow.closed.result === "tied" ? "تعادلت الأصوات، فبقي الموضوع في مرحلته من مساره." : "تم توثيق نتيجة التصويت لهذا البند."} ${nextStepAfterResult(item, flow.closed, false)}`;
  } else if (status === "discussed" && flow.hasVoting) {
    // Every item is decided by the members' vote once its discussion ends. When the
    // topic's route cannot take a vote, the server says why and the chair may postpone.
    const unavailable = !item.voting_available_now;
    actions.push({
      kind: "open_round",
      label: "فتح التصويت للأعضاء",
      disabledReason: unavailable
        ? item.voting_unavailable_reason ?? "لا يُفتح التصويت على هذا البند الآن."
        : !session.meeting.attendance_locked ? "ثبّت سجل الحضور أولاً لفتح التصويت." : !quorumMet(session) && !session.meeting.quorum_continuation ? "النصاب غير مكتمل؛ يلزم قرار الرئيس أو المقرر أولًا." : undefined,
    });
    // The consensus is the chair's own act: it follows the same route and attendance rules as the vote.
    if (options.canDeclareUnanimous) actions.push({ kind: "declare_unanimous", label: "تسجيل قرار بالإجماع", disabledReason: actions[0].disabledReason });
    if (unavailable) actions.push({ kind: "postpone", label: "تأجيل البند" });
    if (options.canRefer) actions.push(refer);
  } else if (status === "postponed") {
    note = "أُجّل هذا البند بسبب موثق.";
  } else if (status === "discussed") {
    // A discussion-only item ends with the council's acknowledgement decision (owner decision, 30 November 2026).
    actions.push({ kind: "decision", label: "صياغة قرار المجلس" });
    if (options.nextItemId) actions.push({ kind: "next_item", label: "الانتقال إلى البند التالي" });
    note = "اكتملت مناقشة هذا البند. صُغ ما قرره المجلس (إحاطة أو توصية) لتضيف عليه التكليفات، وإلا سُجل «أحيط المجلس علماً» عند إنهاء الجلسة.";
  }

  return { actions, note };
}

/** What remains before the council moves on, so the chair is never left without a next step. */
function nextStepAfterResult(item: AgendaDiscussionItem, closed: VotingRound | null | undefined, hasDecision: boolean) {
  return hasDecision ? "أضف تكليفاً إن لزم، ثم انتقل إلى البند التالي."
    : finalSummaryReady(item, closed, false)
    ? "اكتمل البند؛ ينتقل المجلس إلى البند التالي."
    : "احفظ ملخص النتائج لينتقل المجلس إلى البند التالي.";
}

/** Everything that still stops the chair from ending the session, in agenda order. */
export function completionBlockers(session: LiveMeetingSession, ordered: AgendaDiscussionItem[], rounds: VotingRound[], decisions: Decision[], referrals: ItemReferral[] = []) {
  const blockers: string[] = [];
  if (!session.meeting.attendance_locked) blockers.push("تثبيت سجل الحضور.");
  if (!quorumMet(session) && !session.meeting.quorum_continuation) blockers.push("اكتمال النصاب أو قرار الرئيس أو المقرر بالمتابعة بنصاب غير مكتمل.");

  ordered.forEach((item) => {
    const label = `البند ${item.agenda_order} «${item.topic?.title_ar ?? "موضوع الاجتماع"}»`;
    const open = rounds.some((round) => round.agenda_item_id === item.id && round.status === "open")
      || session.open_voting_rounds.some((round) => round.agenda_item_id === item.id);
    const closed = latestClosedRound(rounds, item.id);
    if (!["discussed", "postponed"].includes(item.agenda_status ?? "pending")) blockers.push(`${label}: إنهاء المناقشة أو تأجيل البند بسبب موثق.`);
    const summaryExempt = decisions.some((decision) => decision.agenda_item_id === item.id) || isReferred(item, referrals);
    if (summaryExempt) { /* the decision or the referral records the outcome */ }
    else if ((item.discussion_notes ?? "").trim().length < 5) blockers.push(`${label}: حفظ ملخص النتائج والتوصيات.`);
    else if (closed?.closed_at && item.updated_at && new Date(item.updated_at).getTime() < new Date(closed.closed_at).getTime()) blockers.push(`${label}: تحديث الملخص النهائي بعد احتساب نتيجة التصويت.`);
    if (item.requires_voting && open) blockers.push(`${label}: إغلاق جولة التصويت المفتوحة واحتساب النتيجة.`);
    else if (item.requires_voting && item.agenda_status !== "postponed" && !closed && !isReferred(item, referrals)) blockers.push(`${label}: إجراء التصويت وإغلاق الجولة.`);
    if (closed?.result === "approved" && !decisions.some((decision) => decision.agenda_item_id === item.id)) blockers.push(`${label}: صياغة القرار المعتمد بعد نتيجة الموافقة.`);
  });

  return blockers;
}
