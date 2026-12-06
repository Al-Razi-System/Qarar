import type { Meta, StoryObj } from "@storybook/nextjs-vite";
import type { OpeningItemView } from "../../model/agenda-structure";
import { AgendaApprovalView, PreviousDecisionsView, PreviousMinutesView } from "./opening-item-views";

/** What the council reads under each opening item. */
const meta: Meta = { title: "الاجتماعات/بنود الافتتاح" };
export default meta;
type Story = StoryObj;

const prev = { meeting_id: "p", meeting_no: "M-2026-014", title_ar: "الاجتماع الدوري الثاني", scheduled_date: "2026-10-12" };
const wrap = (node: React.ReactNode) => <div className="max-w-4xl rounded-q-card border border-q-border bg-q-surface p-6">{node}</div>;
export const جدول_الأعمال: Story = {
  render: () => wrap(<AgendaApprovalView agenda={[
    { agenda_item_id: "1", agenda_order: 1, title_ar: "اعتماد الخطة الدراسية لبرنامج الحوسبة", topic_no: "T-101", domain_id: "a", domain_name_ar: "الشؤون الأكاديمية" },
    { agenda_item_id: "2", agenda_order: 2, title_ar: "طلب فتح شعبة إضافية", topic_no: "T-102", domain_id: "a", domain_name_ar: "الشؤون الأكاديمية" },
    { agenda_item_id: "3", agenda_order: 3, title_ar: "ميزانية المختبرات", topic_no: "T-103", domain_id: "b", domain_name_ar: "الشؤون المالية" },
  ]} />),
};
const minutesView: OpeningItemView = { item: { key: "previous_minutes_approval", order: 2, status: "in_discussion" }, default_resolution_text: "", can_run: true, previous_meeting: prev,
  minutes: { text: "## محضر الاجتماع الدوري الثاني\n\nافتتح الرئيس الاجتماع، وأُقرّ جدول الأعمال.\n\n- اعتُمدت الخطة\n- أُجّل بند الميزانية", approved_at: "2026-10-20" } };
export const المحضر_السابق_من_النظام: Story = { render: () => wrap(<PreviousMinutesView meetingId="m" view={minutesView} onChanged={() => undefined} />) };
export const المحضر_غير_موجود_للرئيس: Story = { render: () => wrap(<PreviousMinutesView meetingId="m" view={{ ...minutesView, minutes: null, can_upload: true }} onChanged={() => undefined} />) };
export const متابعة_القرارات: Story = {
  render: () => wrap(<PreviousDecisionsView meetingId="m" onChanged={() => undefined} view={{ item: { key: "previous_decisions_follow_up", order: 3, status: "in_discussion" }, default_resolution_text: "", can_run: true, previous_meeting: prev,
    summary: { total: 3, completed: 1, overdue: 1, not_started: 0, average_progress: 63 },
    decisions: [{ decision_id: "d1", decision_no: "D-2026-031", decision_text: "اعتماد الخطة الدراسية المحدّثة وإبلاغ الأقسام.", agenda_title_ar: "الخطة الدراسية", tasks: [
      { id: "t1", action_no: "A-1", title_ar: "إبلاغ الأقسام بالخطة", status: "completed", progress_percent: 100, due_date: "2026-10-30", overdue: false, assignee_ar: "د. هدى" },
      { id: "t2", action_no: "A-2", title_ar: "تحديث دليل الطالب", status: "in_progress", progress_percent: 55, due_date: "2026-11-15", overdue: true, assignee_ar: "د. خالد" }] }] }} />),
};
