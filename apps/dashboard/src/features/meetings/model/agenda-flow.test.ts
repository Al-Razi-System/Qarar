import { describe, expect, it } from "vitest";
import { activeAgendaItemId, agendaItemState, chairActions, completionBlockers, itemFlow, sortAgenda, voteOutcomeLabel, voteTallyLabel } from "./agenda-flow";
import type { AgendaDiscussionItem, Decision, ItemReferral, LiveMeetingSession, VotingRound } from "./live-meeting";

function session(overrides: Partial<LiveMeetingSession["meeting"]> = {}, quorumStatus = "met"): LiveMeetingSession {
  return {
    viewer: { user_id: "u1", full_name_ar: "الرئيس", mode: "chair", is_roster_member: true, can_manage_session: true, can_operate_attendance: true,
      can_create_checkin: true, can_verify_attendance: true, can_lock_attendance: true, can_record_proceedings: false, can_manage_voting: true,
      can_complete_session: true, can_self_check_in: true, can_vote: true },
    meeting: { id: "m", title_ar: "اجتماع", status: "in_progress", updated_at: "2026-10-10T08:00:00Z", attendance_locked: true, ...overrides },
    attendance: [], my_attendance: null,
    quorum: { eligible_members: 3, present_members: 3, actual_percentage: quorumStatus === "met" ? 100 : 30, required_percentage: 60, quorum_status: quorumStatus },
    open_voting_rounds: [],
  };
}
const item = (patch: Partial<AgendaDiscussionItem> = {}): AgendaDiscussionItem => ({ id: "a1", agenda_order: 1, agenda_status: "pending", requires_voting: true, topic: { id: "t1", title_ar: "الخطة" }, ...patch });
const open: VotingRound = { id: "r1", agenda_item_id: "a1", status: "open", eligible_voter_count: 3, votes_cast_count: 1 };
const approved: VotingRound = { id: "r1", agenda_item_id: "a1", status: "closed", result: "approved", closed_at: "2026-10-10T09:00:00Z" };
const decision: Decision = { id: "d1", decision_no: "ق-1", agenda_item_id: "a1", decision_status: "ready", decision_text: "نص" };
const kinds = (it_: AgendaDiscussionItem, s: LiveMeetingSession, rounds: VotingRound[] = [], decisions: Decision[] = []) =>
  chairActions(it_, s, itemFlow(it_, s, rounds, decisions));

describe("chairActions", () => {
  it("walks one voting item through the meeting in order", () => {
    const s = session();
    expect(kinds(item(), s).actions.map((a) => a.kind)).toEqual(["start"]);
    expect(kinds(item({ agenda_status: "under_discussion" }), s).actions.map((a) => a.label)).toEqual(["إنهاء المناقشة والانتقال للتصويت", "تأجيل البند"]);
    expect(kinds(item({ agenda_status: "discussed", voting_available_now: true }), s).actions).toEqual([{ kind: "open_round", label: "فتح التصويت للأعضاء", disabledReason: undefined }]);
    expect(kinds(item({ agenda_status: "discussed" }), s, [approved]).actions.map((a) => a.kind)).toEqual(["decision"]);
    const done = kinds(item({ agenda_status: "discussed" }), s, [approved], [decision]);
    expect(done.actions).toEqual([]);
    expect(done.note).toMatch(/^ق-1 · تم إنشاء القرار\./);
    expect(done.note).toMatch(/البند التالي/);
  });

  it("offers to edit a saved decision only when the server allows it", () => {
    const editable = kinds(item({ agenda_status: "discussed" }), session(), [approved], [{ ...decision, can_edit_text: true }]);
    expect(editable.actions).toEqual([{ kind: "edit_decision", label: "تعديل القرار" }]);
    expect(editable.note).toMatch(/^ق-1 · تم إنشاء القرار\./);
    expect(kinds(item({ agenda_status: "discussed" }), session(), [approved], [{ ...decision, can_edit_text: false }]).actions).toEqual([]);
  });

  it("ends a discussion-only item without mentioning a vote", () => {
    expect(kinds(item({ agenda_status: "under_discussion", requires_voting: false }), session()).actions[0].label).toBe("إنهاء المناقشة");
  });

  it("keeps the round open until every eligible member has voted", () => {
    const waiting = kinds(item({ agenda_status: "discussed" }), session(), [open]).actions[0];
    expect(waiting.kind).toBe("close_round");
    expect(waiting.disabledReason).toBe("بانتظار تصويت 2 من الأعضاء المؤهلين قبل الإغلاق.");
    const full = kinds(item({ agenda_status: "discussed" }), session(), [{ ...open, votes_cast_count: 3 }]).actions[0];
    expect(full.disabledReason).toBeUndefined();
  });

  it("counts remaining voters from the participation list when the server returns it", () => {
    const round: VotingRound = { ...open, votes_cast_count: undefined, participation: [{ user_id: "u1", full_name_ar: "أ", has_voted: true }, { user_id: "u2", full_name_ar: "ب", has_voted: false }] };
    expect(itemFlow(item(), session(), [round], []).remainingVoters).toBe(1);
  });

  it("explains why voting cannot open before attendance is locked or without a quorum", () => {
    const ready = item({ agenda_status: "discussed", voting_available_now: true });
    expect(kinds(ready, session({ attendance_locked: false }))).toEqual({ actions: [], note: "ثبّت سجل الحضور قبل بدء المناقشة." });
    expect(kinds(ready, session({}, "not_met"))).toEqual({ actions: [], note: "بانتظار اختيار رئيس المجلس أو مقرره: تأجيل الاجتماع أو المتابعة بنصاب غير مكتمل." });
    const allowed = session({ quorum_continuation: { authorized_by: "chair", authorized_at: "2026-10-19", reason: "قرار موثق", quorum: {} } }, "not_met");
    expect(kinds(ready, allowed).actions[0]).toEqual({ kind: "open_round", label: "فتح التصويت للأعضاء", disabledReason: undefined });
  });

  it("opens the vote only after the discussion, and says why when the route cannot be voted on", () => {
    expect(kinds(item({ voting_available_now: true }), session()).actions.map((a) => a.kind)).toEqual(["start"]);
    const blocked = kinds(item({ agenda_status: "discussed", voting_available_now: false, voting_unavailable_reason: "مرحلة «عرض» لا تحدد ما يحدث عند القبول والرفض." }), session());
    expect(blocked.actions).toEqual([
      { kind: "open_round", label: "فتح التصويت للأعضاء", disabledReason: "مرحلة «عرض» لا تحدد ما يحدث عند القبول والرفض." },
      { kind: "postpone", label: "تأجيل البند" },
    ]);
    expect(kinds(item({ agenda_status: "discussed" }), session()).actions[0].disabledReason).toBe("لا يُفتح التصويت على هذا البند الآن.");
  });

  it("explains that a tie leaves the topic where it was", () => {
    expect(kinds(item({ agenda_status: "discussed" }), session(), [{ ...approved, result: "tied" }]).note)
      .toMatch(/^تعادلت الأصوات، فبقي الموضوع في مرحلته من مساره\./);
  });

  it("offers the rejection decision after a rejected vote, so assignments can follow", () => {
    const rejected = kinds(item({ agenda_status: "discussed" }), session(), [{ ...approved, result: "rejected" }]);
    expect(rejected.actions[0]).toMatchObject({ kind: "decision", label: "صياغة قرار عدم الموافقة" });
    expect(rejected.note).toMatch(/عند إنهاء الجلسة/);
  });
  it("offers the council's decision for a discussed item without a vote", () => {
    const discussed = kinds(item({ agenda_status: "discussed", requires_voting: false }), session());
    expect(discussed.actions[0]).toMatchObject({ kind: "decision", label: "صياغة قرار المجلس" });
  });
  it("offers nothing more once the discussion-only item has its decision", () => {
    const decided = kinds(item({ agenda_status: "discussed", requires_voting: false }), session(), [], [{ id: "d", decision_no: "DEC-1", agenda_item_id: "a1", decision_status: "ready_for_approval", decision_text: "أحيط المجلس علماً." }]);
    expect(decided.actions.some((action) => action.kind === "decision")).toBe(false);
  });
});

describe("agenda state and focus", () => {
  it("names each stage in words", () => {
    const s = session();
    const state = (it_: AgendaDiscussionItem, rounds: VotingRound[] = [], decisions: Decision[] = []) => agendaItemState(it_, itemFlow(it_, s, rounds, decisions)).label;
    expect(state(item())).toBe("لم يبدأ");
    expect(state(item({ agenda_status: "under_discussion" }))).toBe("قيد المناقشة");
    expect(state(item({ agenda_status: "discussed" }), [open])).toBe("التصويت مفتوح");
    expect(state(item({ agenda_status: "discussed" }), [approved])).toBe("بانتظار صياغة القرار");
    expect(state(item({ agenda_status: "discussed" }), [approved], [decision])).toBe("صدر القرار");
    expect(state(item({ agenda_status: "postponed" }))).toBe("مؤجل");
  });

  it("focuses the item in progress, otherwise the first with work left", () => {
    const first = item({ agenda_status: "discussed", requires_voting: false, discussion_notes: "ملخص كافٍ" });
    const second = item({ id: "a2", agenda_order: 2, requires_voting: false });
    const third = item({ id: "a3", agenda_order: 3, agenda_status: "under_discussion", requires_voting: false });
    expect(activeAgendaItemId(session(), sortAgenda([second, first]), [], [])).toBe("a2");
    expect(activeAgendaItemId(session(), sortAgenda([third, second, first]), [], [])).toBe("a3");
    expect(activeAgendaItemId(session(), [first], [], [])).toBeNull();
  });
});

describe("moving on after an item's discussion", () => {
  it("does not return to an earlier item that only lacks its summary", () => {
    const first = item({ agenda_status: "discussed", requires_voting: false, discussion_notes: undefined });
    const second = item({ id: "a2", agenda_order: 2, agenda_status: "under_discussion", requires_voting: false });
    const third = item({ id: "a3", agenda_order: 3, requires_voting: false });
    expect(activeAgendaItemId(session(), [first, second, third], [], [])).toBe("a2");
    const secondDone = { ...second, agenda_status: "discussed", discussion_notes: "ملخص كافٍ" };
    expect(activeAgendaItemId(session(), [first, secondDone, third], [], [])).toBe("a3");
    const thirdDone = { ...third, agenda_status: "discussed", discussion_notes: "ملخص كافٍ" };
    expect(activeAgendaItemId(session(), [first, secondDone, thirdDone], [], [])).toBe("a1");
  });
});

describe("staying on a decided item", () => {
  it("holds the council on the item with a decision until the next item starts, and offers to move on", () => {
    const first = item({ agenda_status: "discussed", discussion_notes: undefined });
    const second = item({ id: "a2", agenda_order: 2, requires_voting: false });
    expect(activeAgendaItemId(session(), [first, second], [approved], [decision])).toBe("a1");
    const flow = itemFlow(first, session(), [approved], [decision]);
    expect(chairActions(first, session(), flow, { nextItemId: "a2" }).actions.map((action) => action.kind)).toEqual(["next_item"]);
    const started = { ...second, agenda_status: "under_discussion" };
    expect(activeAgendaItemId(session(), [first, started], [approved], [decision])).toBe("a2");
  });
});

describe("postponed items", () => {
  it("need no vote: they neither hold the focus nor block the end of the session", () => {
    const postponed = item({ agenda_status: "postponed", discussion_notes: "سبب التأجيل" });
    expect(activeAgendaItemId(session(), [postponed], [], [])).toBeNull();
    expect(completionBlockers(session(), [postponed], [], [])).toEqual([]);
  });
});

describe("completionBlockers", () => {
  it("is empty only when every item is finished, summarised, voted and decided", () => {
    const finished = item({ agenda_status: "discussed", discussion_notes: "الملخص النهائي", updated_at: "2026-10-10T09:30:00Z" });
    expect(completionBlockers(session(), [finished], [approved], [decision])).toEqual([]);
    expect(completionBlockers(session(), [finished], [approved], [])).toEqual(["البند 1 «الخطة»: صياغة القرار المعتمد بعد نتيجة الموافقة."]);
    expect(completionBlockers(session({ attendance_locked: false }), [], [], [])).toEqual(["تثبيت سجل الحضور."]);
  });

  it("asks for the final summary again when it is older than the vote result", () => {
    const stale = item({ agenda_status: "discussed", discussion_notes: "ملاحظات أولية", updated_at: "2026-10-10T08:30:00Z" });
    const rejected: VotingRound = { ...approved, result: "rejected" };
    expect(completionBlockers(session(), [stale], [rejected], [])).toEqual(["البند 1 «الخطة»: تحديث الملخص النهائي بعد احتساب نتيجة التصويت."]);
  });

  it("does not ask for a summary of an item that has a written decision or went to another unit", () => {
    const noSummary = item({ agenda_status: "discussed", discussion_notes: undefined });
    expect(completionBlockers(session(), [noSummary], [approved], [decision])).toEqual([]);
    const referral: ItemReferral = { agenda_item_id: "a1", referral_id: "f1", to_unit_id: "u9", to_unit_name_ar: "لجنة الخطط", reason: "يحتاج دراسة اللجنة", status: "pending", referred_at: "2026-10-10T09:00:00Z" };
    expect(completionBlockers(session(), [noSummary], [], [], [referral]).some((blocker) => blocker.includes("ملخص"))).toBe(false);
  });

  it("still asks for it when the vote gave no decision", () => {
    const noSummary = item({ agenda_status: "discussed", discussion_notes: undefined });
    expect(completionBlockers(session(), [noSummary], [{ ...approved, result: "tied" }], [])).toEqual(["البند 1 «الخطة»: حفظ ملخص النتائج والتوصيات."]);
  });
});

describe("referred items", () => {
  const referral: ItemReferral = { agenda_item_id: "a1", referral_id: "f1", to_unit_id: "u9", to_unit_name_ar: "لجنة الخطط", reason: "يحتاج دراسة اللجنة", status: "pending", referred_at: "2026-10-10T09:00:00Z" };
  const referredKinds = (it_: AgendaDiscussionItem, canRefer: boolean, referrals: ItemReferral[] = []) =>
    chairActions(it_, session(), itemFlow(it_, session(), [], [], referrals), { canRefer });

  it("offers the chair a referral once the discussion starts and until a vote opens", () => {
    expect(referredKinds(item(), true).actions.map((a) => a.kind)).toEqual(["start"]);
    expect(referredKinds(item({ agenda_status: "under_discussion" }), true).actions.map((a) => a.kind)).toEqual(["end", "postpone", "refer"]);
    expect(referredKinds(item({ agenda_status: "discussed", voting_available_now: true }), true).actions.map((a) => a.kind)).toEqual(["open_round", "refer"]);
    expect(chairActions(item({ agenda_status: "discussed" }), session(), itemFlow(item({ agenda_status: "discussed" }), session(), [open], []), { canRefer: true }).actions.map((a) => a.kind)).toEqual(["close_round"]);
  });

  it("offers no referral to anyone but the chair", () => {
    expect(referredKinds(item({ agenda_status: "under_discussion" }), false).actions.map((a) => a.kind)).toEqual(["end", "postpone"]);
  });

  it("shows where a referred item went and offers no vote on it", () => {
    const referred = item({ agenda_status: "discussed", voting_available_now: true });
    const result = referredKinds(referred, true, [referral]);
    expect(result.actions).toEqual([]);
    expect(result.note).toBe("أُحيل البند إلى لجنة الخطط، بانتظار قبولها.");
    expect(referredKinds(referred, true, [{ ...referral, status: "accepted" }]).note).toBe("أُحيل البند إلى لجنة الخطط، وقبلت الإحالة.");
    expect(referredKinds(referred, true, [{ ...referral, status: "rejected" }]).note).toBe("أُحيل البند إلى لجنة الخطط، ورفضت الإحالة.");
    expect(agendaItemState(referred, itemFlow(referred, session(), [], [], [referral]))).toEqual({ label: "محال إلى لجنة الخطط", tone: "info" });
  });

  it("need no vote: once summarised they neither hold the focus nor block the end of the session", () => {
    const referred = item({ agenda_status: "discussed", discussion_notes: "ملخص المناقشة" });
    expect(activeAgendaItemId(session(), [referred], [], [], [referral])).toBeNull();
    expect(completionBlockers(session(), [referred], [], [], [referral])).toEqual([]);
    expect(completionBlockers(session(), [referred], [], [])).toEqual(["البند 1 «الخطة»: إجراء التصويت وإغلاق الجولة."]);
  });
});

describe("unanimous decision by the chair", () => {
  const ready = item({ agenda_status: "discussed", voting_available_now: true });
  const withUnanimity = (it_: AgendaDiscussionItem, s = session()) => chairActions(it_, s, itemFlow(it_, s, [], []), { canDeclareUnanimous: true });

  it("offers both ways to settle the item to the chair only, vote first", () => {
    expect(withUnanimity(ready).actions).toEqual([
      { kind: "open_round", label: "فتح التصويت للأعضاء", disabledReason: undefined },
      { kind: "declare_unanimous", label: "تسجيل قرار بالإجماع", disabledReason: undefined },
    ]);
    expect(kinds(ready, session()).actions.map((a) => a.kind)).toEqual(["open_round"]);
  });

  it("disables the consensus with the route's reason, like the vote", () => {
    const reason = "مرحلة «عرض» لا تحدد ما يحدث عند القبول والرفض.";
    const blocked = withUnanimity(item({ agenda_status: "discussed", voting_available_now: false, voting_unavailable_reason: reason }));
    expect(blocked.actions.find((a) => a.kind === "declare_unanimous")?.disabledReason).toBe(reason);
  });

  it("is not offered before the discussion ends, while a vote is open, or after the item is settled", () => {
    expect(withUnanimity(item({ agenda_status: "under_discussion" })).actions.map((a) => a.kind)).not.toContain("declare_unanimous");
    const s = session();
    expect(chairActions(ready, s, itemFlow(ready, s, [open], []), { canDeclareUnanimous: true }).actions.map((a) => a.kind)).toEqual(["close_round", "close_round_early"]);
    expect(chairActions(ready, s, itemFlow(ready, s, [approved], []), { canDeclareUnanimous: true }).actions.map((a) => a.kind)).toEqual(["decision"]);
  });

  it("names a consensus result without counting votes", () => {
    const consensus: VotingRound = { ...approved, resolution_method: "chair_unanimous", unanimity_present_count: 5 };
    expect(voteOutcomeLabel(consensus)).toBe("موافقة بالإجماع");
    expect(voteOutcomeLabel({ ...consensus, result: "rejected" })).toBe("رفض بالإجماع");
    expect(voteOutcomeLabel(approved)).toBe("موافقة");
    expect(agendaItemState(item({ agenda_status: "discussed" }), itemFlow(item({ agenda_status: "discussed" }), session(), [consensus], [])).label).toBe("بانتظار صياغة القرار");
  });
});

describe("voteTallyLabel", () => {
  it("names a unanimous declaration with the present members, never zero votes", () => {
    expect(voteTallyLabel({ resolution_method: "chair_unanimous", result: "approved", unanimity_present_count: 11 })).toBe("موافقة بالإجماع بحضور 11 عضواً، دون تصويت فردي");
    expect(voteTallyLabel({ resolution_method: "chair_unanimous", result: "rejected", unanimity_present_count: null })).toBe("رفض بالإجماع، دون تصويت فردي");
  });
  it("gives the counts of a member vote", () => {
    expect(voteTallyLabel({ resolution_method: "member_vote", result: "approved", approve_count: 7, reject_count: 2, abstain_count: null })).toBe("موافق 7 · غير موافق 2 · ممتنع 0");
  });
});

it("keeps every decision of the item in the council's order and edits none from the dock when there are several", () => {
  const second = { ...decision, id: "d2", decision_no: "ق-2", item_order: 2, can_edit_text: true };
  const done = item({ agenda_status: "discussed" });
  const flow = itemFlow(done, session(), [approved], [second, { ...decision, item_order: 1, can_edit_text: true }]);
  expect(flow.decisions.map((row) => row.id)).toEqual(["d1", "d2"]);
  expect(flow.decision?.id).toBe("d1");
  const { actions, note } = chairActions(done, session(), flow);
  expect(actions).toEqual([]);
  expect(note).toContain("عدد قرارات الموضوع: 2.");
});
