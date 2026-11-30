import type { Report, ReportColumn, ReportSheet, ReportTone } from "@/shared/lib/excel-report";
import type { Metric } from "@/shared/ui/metric-strip";
import type { RhythmSession, SessionOutcome } from "@/shared/ui/session-rhythm";
import type { Share } from "@/shared/ui/share-bar";

export type CouncilState = "stalled" | "attention" | "regular" | "inactive";

export type CouncilRow = {
  id: string;
  name_ar: string;
  parent_name_ar: string | null;
  state: CouncilState;
  leads?: boolean;
  follows?: boolean;
  /** extraordinary: emergency meetings outside the plan cycle, counted apart and never measured against it. */
  sessions: { on_time: number; late: number; missed: number; overdue: number; upcoming: number; cancelled: number; due: number; extraordinary?: number };
  marks: Array<{ meeting_id: string; outcome: SessionOutcome; late_days: number; due_on: string }>;
  next_due: string | null;
  attendance: { present: number; recorded: number };
  minutes: { avg_days: number | null; pending: number };
  tasks: { total: number; done: number; overdue: number };
  decisions: number;
  violations: { open: number; escalated: number };
  decision_stats: {
    total: number; untyped: number; needs_execution: number; executed: number; overdue_execution: number;
    by_outcome: Array<{ kind: string; count: number }>; by_type: Array<{ name_ar: string; count: number }>;
    executors: { people: number; units: number };
  };
  topics: { total: number; regulated: number; direct: number; exception: number; legacy: number; ungoverned: number; discussed: number };
};

export type Overview = {
  academic_year_start: string;
  academic_years: string[];
  summary: { total: number; regular: number; attention: number; stalled: number; inactive: number };
  councils: CouncilRow[];
};

export type SessionRow = {
  meeting_id: string;
  title_ar: string;
  sequence_no: number | null;
  planned_on: string;
  due_on: string;
  scheduled_on: string;
  held_on: string | null;
  status: string;
  outcome: SessionOutcome | "extraordinary";
  late_days: number;
  present: number | null;
  recorded: number | null;
  minutes_approved_on: string | null;
  decisions: number;
  link: string;
};

export type CouncilPerformance = {
  academic_year_start: string;
  council: CouncilRow & { chair_name_ar: string | null; member_count: number };
  sessions: SessionRow[];
  violations: Array<{ id: string; rule_name_ar: string; subject_label: string; link: string | null; due_since: string; escalation_level: number }>;
};

const locale = "ar-SA-u-ca-gregory-nu-latn";
const day = (value: string) => new Date(`${value}T00:00:00`);

export const stateLabel: Record<CouncilState, string> = { stalled: "متعثر", attention: "يحتاج متابعة", regular: "منتظم", inactive: "غير مفعّل" };
export const stateTone: Record<CouncilState, "danger" | "warning" | "success" | "neutral"> = { stalled: "danger", attention: "warning", regular: "success", inactive: "neutral" };

/** «يوم واحد»، «يومان»، «3 أيام»، «11 يومًا». */
export function days(count: number) {
  if (count === 1) return "يوم واحد";
  if (count === 2) return "يومان";
  return count >= 3 && count <= 10 ? `${count} أيام` : `${count} يومًا`;
}

export const shortDate = (value: string) => day(value).toLocaleDateString(locale, { day: "numeric", month: "long" });
export const monthName = (value: string) => day(value).toLocaleDateString(locale, { month: "long" });
/** «2026–2027» from the day the academic year starts. */
export const academicYearLabel = (start: string) => { const year = day(start).getFullYear(); return `${year}–${year + 1}`; };
export const percent = (part: number, whole: number) => (whole > 0 ? `${Math.round((part / whole) * 100)}%` : "—");

/** One sentence for a council's rhythm, said the way a follower would. */
export function rhythmSentence(sessions: CouncilRow["sessions"], marks: CouncilRow["marks"]) {
  const extra = sessions.extraordinary ?? 0;
  const extraNote = extra === 0 ? "" : extra === 1 ? "، وعقد اجتماعًا استثنائيًا خارج الدورة" : extra === 2 ? "، وعقد اجتماعين استثنائيين خارج الدورة" : `، وعقد ${extra} اجتماعات استثنائية خارج الدورة`;
  return cycleSentence(sessions, marks) + extraNote;
}

function cycleSentence(sessions: CouncilRow["sessions"], marks: CouncilRow["marks"]) {
  if (sessions.due === 0) return sessions.upcoming > 0 ? "لم يحِن موعد أي جلسة بعد" : "لا جلسات في هذا العام";
  const notHeld = sessions.missed + sessions.overdue;
  if (notHeld === 0 && sessions.late === 0) return "كل الجلسات في موعدها";
  const parts: string[] = [];
  if (sessions.late > 0) {
    const worst = Math.max(...marks.filter((mark) => mark.outcome === "late").map((mark) => mark.late_days));
    parts.push(sessions.late === 1 ? `جلسة تأخرت ${days(worst)}` : `${sessions.late} جلسات تأخرت، أطولها ${days(worst)}`);
  }
  if (notHeld > 0) parts.push(notHeld === 1 ? "جلسة لم تنعقد" : notHeld === 2 ? "جلستان لم تنعقدا" : `${notHeld} جلسات لم تنعقد`);
  return parts.join("، و");
}

export function outcomeCaption(session: Pick<SessionRow, "outcome" | "late_days" | "due_on">) {
  switch (session.outcome) {
    case "on_time": return "في موعدها";
    case "late": return `تأخرت ${days(session.late_days)}`;
    case "missed": return "لم تنعقد";
    case "overdue": return `لم تنعقد، مضى ${days(session.late_days)}`;
    case "cancelled": return "أُلغيت أو أُجّلت";
    case "extraordinary": return "اجتماع استثنائي خارج الدورة";
    default: return shortDate(session.due_on);
  }
}

export const compactRhythm = (row: CouncilRow): RhythmSession[] =>
  row.marks.map((mark) => ({ key: mark.meeting_id, outcome: mark.outcome, lateDays: mark.late_days }));

/** The plan cycle's rhythm: an extraordinary meeting is outside it and listed with the sessions instead. */
export const fullRhythm = (sessions: SessionRow[]): RhythmSession[] =>
  sessions.filter((session): session is SessionRow & { outcome: SessionOutcome } => session.outcome !== "extraordinary").map((session) => ({ key: session.meeting_id, outcome: session.outcome, lateDays: session.late_days, heading: monthName(session.due_on), caption: outcomeCaption(session) }));

/** Targets the bars are drawn against. They describe good practice; they are not database rules. */
export const targets = { onTime: 0.9, attendance: 0.75, minutesDays: 7, tasks: 0.8 } as const;

export function councilMetrics(row: CouncilRow): Metric[] {
  const { sessions, attendance, minutes, tasks } = row;
  const onTime = sessions.due > 0 ? sessions.on_time / sessions.due : null;
  const attended = attendance.recorded > 0 ? attendance.present / attendance.recorded : null;
  const done = tasks.total > 0 ? tasks.done / tasks.total : null;
  return [
    {
      label: "الانعقاد في الموعد", value: sessions.due > 0 ? `${sessions.on_time} من ${sessions.due}` : "—",
      note: "المستهدف 9 من كل 10 جلسات", ratio: onTime, target: targets.onTime,
      tone: onTime != null && onTime < 0.5 ? "danger" : onTime != null && onTime < targets.onTime ? "accent" : "primary",
    },
    {
      label: "متوسط الحضور", value: percent(attendance.present, attendance.recorded),
      note: attended == null ? "لم يُسجَّل حضور بعد" : attended >= targets.attendance ? "أعلى من المستهدف 75%" : "أقل من المستهدف 75%",
      ratio: attended, target: targets.attendance, tone: attended != null && attended < targets.attendance ? "accent" : "primary",
    },
    {
      label: "اعتماد المحضر", value: minutes.avg_days == null ? "—" : days(Math.round(minutes.avg_days)),
      note: minutes.pending > 0 ? `${minutes.pending === 1 ? "محضر واحد" : `${minutes.pending} محاضر`} بانتظار الاعتماد، والمهلة 7 أيام` : "المهلة 7 أيام",
      ratio: minutes.avg_days == null ? null : minutes.avg_days / (targets.minutesDays * 2), target: 0.5,
      tone: minutes.avg_days != null && minutes.avg_days > targets.minutesDays ? "accent" : "primary",
    },
    {
      label: "تنفيذ التكليفات", value: tasks.total > 0 ? `${tasks.done} من ${tasks.total}` : "—",
      note: tasks.total === 0 ? "لا تكليفات هذا العام" : tasks.overdue > 0 ? `${tasks.overdue === 1 ? "واحد تجاوز" : `${tasks.overdue} تجاوزت`} موعده` : "لا تكليفات متأخرة",
      ratio: done, target: targets.tasks, tone: tasks.overdue > 0 ? "accent" : "primary",
    },
  ];
}

const outcome: Record<string, { label: string; tone: Share["tone"] }> = {
  approval: { label: "موافقة", tone: "primary" }, rejection: { label: "رفض", tone: "danger" }, acknowledgement: { label: "إحاطة", tone: "link" }, postponement: { label: "تأجيل", tone: "accent" },
  referral: { label: "إحالة", tone: "link" }, return: { label: "إعادة", tone: "warning" }, undecided: { label: "بلا حسم", tone: "muted" },
};

/** Decisions split by what the council decided. An outcome the product does not name yet is shown as «غير مصنف». */
export const decisionShares = (stats: CouncilRow["decision_stats"]): Share[] =>
  stats.by_outcome.map(({ kind, count }) => ({ key: kind, count, label: outcome[kind]?.label ?? "غير مصنف", tone: outcome[kind]?.tone ?? "muted" }));

/** Topics the council handled, governed ones apart from the three kinds that bypass a governed route. */
export const topicShares = (topics: CouncilRow["topics"]): Share[] => [
  { key: "regulated", label: "محوكمة بمسار معتمد", count: topics.regulated, tone: "primary" },
  { key: "direct", label: "مباشرة بلا مسار", count: topics.direct, tone: "accent" },
  { key: "exception", label: "باستثناء", count: topics.exception, tone: "warning" },
  { key: "legacy", label: "قديمة بلا مسار", count: topics.legacy, tone: "muted" },
];

export function executorsText({ people, units }: CouncilRow["decision_stats"]["executors"]) {
  const parts = [people > 0 ? (people === 1 ? "شخص واحد" : `${people} أشخاص`) : null, units > 0 ? (units === 1 ? "جهة واحدة" : `${units} جهات`) : null].filter(Boolean);
  return parts.length > 0 ? parts.join(" و") : "لا أحد بعد";
}

export type Activity = {
  topics: Array<{ id: string; topic_no: string | null; title_ar: string; governance_source: string; agenda_status: string; meeting_id: string; meeting_title_ar: string; meeting_date: string; decision_no: string | null; outcome_kind: string | null; link: string }>;
  decisions: Array<{ id: string; decision_no: string | null; decision_text: string; outcome_kind: string; type_name_ar: string | null; issued_at: string; meeting_id: string | null; meeting_title_ar: string | null; topic_title_ar: string | null; tasks: number; tasks_done: number; link: string | null }>;
  tasks: Array<{ id: string; action_no: string | null; title_ar: string; status: string; due_date: string | null; overdue: boolean; assignee_name_ar: string | null; assignee_unit_ar: string | null; decision_no: string | null; meeting_id: string | null; link: string }>;
};

export const outcomeLabel = (kind: string | null) => (kind ? outcome[kind]?.label ?? "غير مصنف" : "—");
export const isGoverned = (source: string) => source === "regulated";
export const governanceLabel = (source: string) => ({ regulated: "محوكم", custom: "مباشر", exception: "باستثناء" } as Record<string, string>)[source] ?? "قديم بلا مسار";
export const agendaLabel = (status: string) => (status === "discussed" ? "نوقش" : status === "pending" ? "لم يُناقش بعد" : "في الجدول");
export const taskDone = (status: string) => status === "completed" || status === "closed";
export const taskStatusLabel = (status: string) => ({ new: "جديد", in_progress: "قيد التنفيذ", submitted: "بانتظار التحقق", completed: "منجز", closed: "مغلق", overdue: "متأخر" } as Record<string, string>)[status] ?? "قيد التنفيذ";

export type TopicState = "stalled" | "returned" | "in_progress" | "finished";
export type TopicRow = {
  id: string; topic_no: string | null; title_ar: string; category_name_ar: string | null; governance_source: string; state: TopicState;
  at_council_id: string | null; at_council_name_ar: string | null; waiting_days: number | null; age_days: number; created_on: string;
  steps_total: number; steps_done: number; listed_count: number; decision_no: string | null; outcome_kind: string | null;
  tasks: number; tasks_done: number; link: string;
};
export type TopicsFollowUp = {
  academic_year_start: string;
  summary: { total: number; in_progress: number; stalled: number; returned: number; finished: number; ungoverned: number; avg_days_to_finish: number | null; avg_waiting_days: number | null };
  by_council: Array<{ id: string; name_ar: string; open: number; stalled: number; longest_wait: number }>;
  by_category: Array<{ name_ar: string; total: number; finished: number; avg_days_to_finish: number | null }>;
  topics: TopicRow[];
};

export const topicStateLabel: Record<TopicState, string> = { stalled: "متوقف", returned: "مُعاد", in_progress: "قيد المعالجة", finished: "محسوم" };
export const topicStateTone: Record<TopicState, "danger" | "warning" | "info" | "success"> = { stalled: "danger", returned: "warning", in_progress: "info", finished: "success" };

export function topicsMetrics({ summary }: TopicsFollowUp): Metric[] {
  const open = summary.total - summary.finished;
  return [
    { label: "قيد المعالجة الآن", value: String(open), note: summary.stalled > 0 ? `${summary.stalled} منها متوقف` : "لا موضوعات متوقفة",
      ratio: open > 0 ? summary.stalled / open : null, tone: "accent" },
    { label: "متوسط الانتظار الحالي", value: summary.avg_waiting_days == null ? "—" : days(Math.round(summary.avg_waiting_days)), note: "يُعد الموضوع متوقفًا بعد 30 يومًا",
      ratio: summary.avg_waiting_days == null ? null : summary.avg_waiting_days / 60, target: 0.5, tone: (summary.avg_waiting_days ?? 0) > 30 ? "accent" : "primary" },
    { label: "حُسم", value: summary.total > 0 ? `${summary.finished} من ${summary.total}` : "—",
      note: summary.avg_days_to_finish == null ? "لم يُحسم موضوع بعد" : `متوسط مدة الحسم ${days(Math.round(summary.avg_days_to_finish))}`,
      ratio: summary.total > 0 ? summary.finished / summary.total : null },
    { label: "غير محوكمة", value: summary.total > 0 ? `${summary.ungoverned} من ${summary.total}` : "—", note: "مباشرة أو باستثناء أو قديمة بلا مسار",
      ratio: summary.total > 0 ? summary.ungoverned / summary.total : null, tone: "accent" },
  ];
}

export type PersonState = "attention" | "regular" | "no_activity";
export type PersonRow = {
  user_id: string; full_name_ar: string; state: PersonState;
  councils: Array<{ id: string; name_ar: string; role_code: string; role_name_ar: string; attendance?: { present: number; recorded: number } }>;
  attendance: { present: number; recorded: number }; votes: { eligible: number; voted: number };
  minutes: { total: number; signed: number; pending: number }; tasks: { total: number; done: number; overdue: number }; topics_submitted: number;
};
export type PeopleFollowUp = {
  academic_year_start: string;
  summary: { total: number; attention: number; regular: number; no_activity: number; present: number; recorded: number; voted: number; eligible: number; pending_signatures: number; tasks: number; tasks_done: number; tasks_overdue: number };
  councils: Array<{ id: string; name_ar: string }>;
  people: PersonRow[];
};

export const personStateLabel: Record<PersonState, string> = { attention: "يحتاج متابعة", regular: "منتظم", no_activity: "بلا نشاط بعد" };
export const personStateTone: Record<PersonState, "warning" | "success" | "neutral"> = { attention: "warning", regular: "success", no_activity: "neutral" };

/** Below this share of sessions attended or rounds voted in, a member or a council needs attention. Same as the indicators' target. */
export const belowTarget = (part: number, whole: number) => whole > 0 && part * 4 < whole * 3;
const sessionsWord = (count: number) => (count === 1 ? "جلسة واحدة" : count === 2 ? "جلستين" : `${count} جلسات`);

/** A member's figures inside one council when the list is narrowed to it, else across all their councils. */
export function personAttendance(person: PersonRow, councilId = "") {
  return (councilId && person.councils.find((council) => council.id === councilId)?.attendance) || person.attendance;
}

/** Why a member needs attention, in the reader's words. */
export function personReasons(person: PersonRow) {
  const reasons: string[] = [];
  const { attendance, votes } = person;
  if (person.tasks.overdue > 0) reasons.push(person.tasks.overdue === 1 ? "تكليف متأخر" : `${person.tasks.overdue} تكليفات متأخرة`);
  if (person.minutes.pending > 0) reasons.push(person.minutes.pending === 1 ? "محضر ينتظر توقيعه" : `${person.minutes.pending} محاضر تنتظر توقيعه`);
  if (belowTarget(attendance.present, attendance.recorded)) reasons.push(`غاب عن ${sessionsWord(attendance.recorded - attendance.present)} من ${attendance.recorded}`);
  if (belowTarget(votes.voted, votes.eligible)) reasons.push(`لم يصوّت في ${votes.eligible - votes.voted} من ${votes.eligible} جولات`);
  return reasons;
}

/** Why a council is not regular, in the reader's words. */
export function councilReasons(council: CouncilRow) {
  const reasons: string[] = [];
  const last = council.marks[council.marks.length - 1];
  const notHeld = council.sessions.missed + council.sessions.overdue;
  if (council.state === "inactive") return ["المجلس غير مفعّل"];
  if (council.violations.escalated > 0) reasons.push(council.violations.escalated === 1 ? "تجاوز مصعَّد" : `${council.violations.escalated} تجاوزات مصعَّدة`);
  if (notHeld > 0) reasons.push(notHeld === 1 ? "جلسة لم تنعقد" : `${notHeld} جلسات لم تنعقد`);
  if (last?.outcome === "late") reasons.push(`آخر جلسة تأخرت ${days(last.late_days)}`);
  if (belowTarget(council.attendance.present, council.attendance.recorded)) reasons.push(`الحضور ${percent(council.attendance.present, council.attendance.recorded)}`);
  if (council.tasks.overdue > 0) reasons.push(council.tasks.overdue === 1 ? "تكليف متأخر" : `${council.tasks.overdue} تكليفات متأخرة`);
  if (reasons.length === 0 && council.violations.open > 0) reasons.push(council.violations.open === 1 ? "تجاوز مفتوح" : `${council.violations.open} تجاوزات مفتوحة`);
  return reasons;
}

export function peopleMetrics({ summary }: PeopleFollowUp): Metric[] {
  const attended = summary.recorded > 0 ? summary.present / summary.recorded : null;
  return [
    { label: "الحضور", value: percent(summary.present, summary.recorded), note: attended == null ? "لم يُسجَّل حضور بعد" : `${summary.present} حضور من ${summary.recorded}، والمستهدف 75%`,
      ratio: attended, target: targets.attendance, tone: attended != null && attended < targets.attendance ? "accent" : "primary" },
    { label: "المشاركة في التصويت", value: percent(summary.voted, summary.eligible), note: summary.eligible > 0 ? `${summary.voted} صوتًا من ${summary.eligible} مستحقًا` : "لا جولات تصويت مغلقة",
      ratio: summary.eligible > 0 ? summary.voted / summary.eligible : null },
    { label: "محاضر تنتظر التوقيع", value: String(summary.pending_signatures), note: summary.pending_signatures > 0 ? "تعطّل اعتماد المحضر" : "لا توقيعات معلّقة",
      ratio: summary.pending_signatures > 0 ? 1 : 0, tone: "accent" },
    { label: "تنفيذ التكليفات", value: summary.tasks > 0 ? `${summary.tasks_done} من ${summary.tasks}` : "—", note: summary.tasks_overdue > 0 ? `${summary.tasks_overdue} متأخرة` : "لا تكليفات متأخرة",
      ratio: summary.tasks > 0 ? summary.tasks_done / summary.tasks : null, target: targets.tasks, tone: summary.tasks_overdue > 0 ? "accent" : "primary" },
  ];
}

const outcomeWord: Record<SessionRow["outcome"], string> = { extraordinary: "اجتماع استثنائي", on_time: "في موعدها", late: "متأخرة", missed: "لم تنعقد", overdue: "لم تنعقد بعد", cancelled: "ملغاة أو مؤجلة", upcoming: "قادمة" };
const share = (part: number, whole: number) => (whole > 0 ? Math.round((part / whole) * 100) : null);
const col = (header: string, width = 16, tone?: ReportColumn["tone"]): ReportColumn => ({ header, width, tone });
const stateTones: Record<string, ReportTone> = { "متعثر": "bad", "متوقف": "bad", "يحتاج متابعة": "warn", "مُعاد": "warn", "منتظم": "good", "محسوم": "good" };
const byState: ReportColumn["tone"] = (value) => stateTones[String(value)] ?? null;
const positive: ReportColumn["tone"] = (value) => (typeof value === "number" && value > 0 ? "warn" : null);
const lowShare: ReportColumn["tone"] = (value) => (typeof value === "number" && value < 75 ? "warn" : null);
const subtitle = (start: string) => `العام الجامعي ${academicYearLabel(start)}`;

const councilsSheet = (councils: CouncilRow[], title: string): ReportSheet => ({
  name: "المجالس", title, empty: "لا مجالس بهذه التصفية.",
  columns: [col("المجلس", 34), col("الوحدة", 26), col("الحالة", 16, byState), col("سبب المتابعة", 40), col("جلسات مستحقة", 12), col("في موعدها", 11), col("متأخرة", 10, positive),
    col("لم تنعقد", 10, positive), col("نسبة الحضور %", 13, lowShare), col("متوسط اعتماد المحضر (يوم)", 15), col("محاضر معلّقة", 11, positive), col("القرارات", 10),
    col("تحتاج تنفيذًا", 11), col("نُفّذت", 9), col("الموضوعات", 10), col("غير محوكمة", 11, positive), col("التكليفات", 10), col("المنجزة", 9), col("المتأخرة", 10, positive), col("تجاوزات مفتوحة", 12, positive)],
  rows: councils.map((c) => [c.name_ar, c.parent_name_ar, stateLabel[c.state], councilReasons(c).join("، "), c.sessions.due, c.sessions.on_time, c.sessions.late, c.sessions.missed + c.sessions.overdue,
    share(c.attendance.present, c.attendance.recorded), c.minutes.avg_days, c.minutes.pending, c.decision_stats.total, c.decision_stats.needs_execution, c.decision_stats.executed,
    c.topics.total, c.topics.ungoverned, c.tasks.total, c.tasks.done, c.tasks.overdue, c.violations.open]),
});

export const overviewReport = (data: Overview, councils: CouncilRow[]): Report => ({
  filename: `متابعة-المجالس-${academicYearLabel(data.academic_year_start)}`, title: "متابعة المجالس", subtitle: subtitle(data.academic_year_start),
  sheets: [{ ...councilsSheet(councils, "متابعة المجالس"), facts: [["عدد المجالس", councils.length], ["منتظمة", data.summary.regular], ["تحتاج متابعة", data.summary.attention], ["متعثرة", data.summary.stalled]] }],
});

/** One council's report: a summary sheet, then a sheet for each list. */
export function councilReport(data: CouncilPerformance, activity: Activity | null): Report {
  const { council } = data;
  const title = `تقرير أداء ${council.name_ar}`;
  const sheets: ReportSheet[] = [
    { ...councilsSheet([council], title), name: "الملخص", facts: [["المجلس", council.name_ar], ["الحالة", stateLabel[council.state]], ["الرئيس", council.chair_name_ar], ["عدد الأعضاء", council.member_count],
      ["القرارات الصادرة", council.decision_stats.total], ["المنفذون", executorsText(council.decision_stats.executors)]] },
    { name: "الجلسات", title: `جلسات ${council.name_ar}`, empty: "لا جلسات في هذا العام.",
      columns: [col("الجلسة", 40), col("الموعد المخطط", 14), col("آخر موعد", 14), col("تاريخ الانعقاد", 14), col("النتيجة", 15, (v) => (v === "في موعدها" ? "good" : v === "متأخرة" ? "warn" : v === "قادمة" ? null : "bad")),
        col("أيام التأخير", 11, positive), col("الحاضرون", 10), col("المسجَّلون", 10), col("اعتماد المحضر", 14), col("القرارات", 10)],
      rows: data.sessions.map((x) => [x.title_ar, x.planned_on, x.due_on, x.held_on, outcomeWord[x.outcome], x.late_days, x.present, x.recorded, x.minutes_approved_on, x.decisions]) },
  ];
  if (activity) sheets.push(
    { name: "الموضوعات", title: `موضوعات ${council.name_ar}`, empty: "لم يُدرج موضوع.",
      columns: [col("الرقم", 18), col("الموضوع", 44), col("الجلسة", 34), col("تاريخ الجلسة", 14), col("الحوكمة", 16, (v) => (v === "محوكم" ? null : "warn")), col("في الجلسة", 15), col("رقم القرار", 18), col("النتيجة", 12)],
      rows: activity.topics.map((x) => [x.topic_no, x.title_ar, x.meeting_title_ar, x.meeting_date, governanceLabel(x.governance_source), agendaLabel(x.agenda_status), x.decision_no, x.decision_no ? outcomeLabel(x.outcome_kind) : null]) },
    { name: "القرارات", title: `قرارات ${council.name_ar}`, empty: "لم يصدر قرار.",
      columns: [col("الرقم", 18), col("نص القرار", 60), col("الموضوع", 36), col("النتيجة", 12), col("تصنيف الموضوع", 16), col("الجلسة", 34), col("تاريخ الصدور", 14), col("التكليفات", 10), col("المنجز منها", 11)],
      rows: activity.decisions.map((x) => [x.decision_no, x.decision_text, x.topic_title_ar, outcomeLabel(x.outcome_kind), x.type_name_ar, x.meeting_title_ar, x.issued_at.slice(0, 10), x.tasks, x.tasks_done]) },
    { name: "التكليفات", title: `تكليفات ${council.name_ar}`, empty: "لا تكليفات.",
      columns: [col("الرقم", 18), col("التكليف", 44), col("المكلَّف", 26), col("الجهة", 26), col("الموعد", 14), col("الحالة", 16, (v) => (v === "متأخر" ? "bad" : v === "منجز" || v === "مغلق" ? "good" : null)), col("رقم القرار", 18)],
      rows: activity.tasks.map((x) => [x.action_no, x.title_ar, x.assignee_name_ar, x.assignee_unit_ar, x.due_date, x.overdue ? "متأخر" : taskStatusLabel(x.status), x.decision_no]) });
  return { filename: `تقرير-${council.name_ar}-${academicYearLabel(data.academic_year_start)}`, title, subtitle: subtitle(data.academic_year_start), sheets };
}

export const topicsReport = (data: TopicsFollowUp, topics: TopicRow[]): Report => ({
  filename: `متابعة-الموضوعات-${academicYearLabel(data.academic_year_start)}`, title: "متابعة الموضوعات", subtitle: subtitle(data.academic_year_start),
  sheets: [{ name: "الموضوعات", title: "متابعة الموضوعات", empty: "لا موضوعات بهذه التصفية.",
    facts: [["عدد الموضوعات", topics.length], ["متوقفة", data.summary.stalled], ["محسومة", data.summary.finished], ["غير محوكمة", data.summary.ungoverned]],
    columns: [col("الرقم", 18), col("الموضوع", 44), col("التصنيف", 28), col("الحوكمة", 16, (v) => (v === "محوكم" ? null : "warn")), col("الحالة", 14, byState), col("يقف عند", 32), col("أيام الانتظار", 12),
      col("العمر (يوم)", 11), col("مراحل المسار", 11), col("المنجز منها", 11), col("مرات الإدراج", 11), col("رقم القرار", 18), col("النتيجة", 12), col("التكليفات", 10), col("المنجز منها", 11)],
    rows: topics.map((x) => [x.topic_no, x.title_ar, x.category_name_ar, governanceLabel(x.governance_source), topicStateLabel[x.state], x.at_council_name_ar, x.waiting_days, x.age_days,
      x.steps_total, x.steps_done, x.listed_count, x.decision_no, x.decision_no ? outcomeLabel(x.outcome_kind) : null, x.tasks, x.tasks_done]) }],
});

export const peopleReport = (data: PeopleFollowUp, people: PersonRow[], councilId = ""): Report => ({
  filename: `متابعة-الأعضاء-${academicYearLabel(data.academic_year_start)}`, title: "متابعة الأعضاء", subtitle: subtitle(data.academic_year_start),
  sheets: [{ name: "الأعضاء", title: "متابعة الأعضاء", empty: "لا أعضاء بهذه التصفية.",
    facts: [["عدد الأعضاء", people.length], ["المجلس", data.councils.find((c) => c.id === councilId)?.name_ar ?? "كل المجالس"], ["يحتاجون متابعة", people.filter((p) => p.state === "attention").length]],
    columns: [col("العضو", 28), col("الصفة والمجلس", 46), col("الحالة", 16, byState), col("سبب المتابعة", 44), col("حضر", 8), col("غاب", 8, positive), col("من جلسات", 10), col("نسبة الحضور %", 13, lowShare),
      col("صوّت", 8), col("من جولات", 10), col("وقّع محاضر", 11), col("محاضر تنتظره", 12, positive), col("التكليفات", 10), col("المنجزة", 9), col("المتأخرة", 10, positive), col("موضوعات قدّمها", 13)],
    rows: people.map((x) => { const a = personAttendance(x, councilId); return [x.full_name_ar, x.councils.map((c) => `${c.role_name_ar}، ${c.name_ar}`).join("\n"), personStateLabel[x.state], personReasons(x).join("، "),
      a.present, a.recorded - a.present, a.recorded, share(a.present, a.recorded), x.votes.voted, x.votes.eligible, x.minutes.signed, x.minutes.pending, x.tasks.total, x.tasks.done, x.tasks.overdue, x.topics_submitted]; }) }],
});
