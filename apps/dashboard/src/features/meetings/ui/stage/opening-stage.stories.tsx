import type { Meta, StoryObj } from "@storybook/nextjs-vite";
import type { OpeningItem, OpeningItemView } from "../../model/agenda-structure";
import { CouncilTable } from "./council-table";
import { FileViewer } from "./file-viewer";
import { OpeningStage } from "./opening-stage";

/** The opening of the live meeting: the three procedural items, from waiting to confirmed. */
const meta: Meta<typeof OpeningStage> = { title: "الاجتماعات/مرحلة الافتتاح", component: OpeningStage };
export default meta;
type Story = StoryObj<typeof OpeningStage>;

const titles = ["قراءة وإقرار جدول الأعمال", "قراءة وإقرار محضر الاجتماع السابق", "متابعة تنفيذ القرارات السابقة"];
const keys = ["agenda_approval", "previous_minutes_approval", "previous_decisions_follow_up"] as const;
const items = (statuses: Array<OpeningItem["status"]>): OpeningItem[] => keys.map((key, index) => ({
  key, order: index + 1, status: statuses[index] ?? "pending", title_ar: titles[index],
  ...(statuses[index] === "done" ? { resolution_text: "أقرّ المجلس جدول أعمال الاجتماع كما عُرض عليه.", completed_by_name_ar: "خليل الوجيه" } : {}),
}));
const prev = { meeting_id: "p", meeting_no: "M-2026-014", title_ar: "الاجتماع الدوري الخامس", scheduled_date: "2026-10-12" };
const views: Record<string, OpeningItemView> = {
  agenda_approval: { item: { key: "agenda_approval", order: 1, status: "in_discussion" }, default_resolution_text: "أقرّ المجلس جدول أعمال الاجتماع كما عُرض عليه.", can_run: true,
    agenda: [
      { agenda_item_id: "1", agenda_order: 1, title_ar: "متابعة سير اختبارات نهاية الفصل الدراسي الأول", topic_no: "TOP-2026-000001", domain_id: "a", domain_name_ar: "الشؤون الأكاديمية والتعليمية" },
      { agenda_item_id: "2", agenda_order: 2, title_ar: "متابعة تنفيذ مشاريع استراتيجية الجامعة", topic_no: "TOP-2026-000002", domain_id: "b", domain_name_ar: "الجودة والتطوير" },
    ] },
  previous_decisions_follow_up: { item: { key: "previous_decisions_follow_up", order: 3, status: "in_discussion" }, default_resolution_text: "اطّلع المجلس على مستوى تنفيذ قرارات الاجتماع السابق.", can_run: true, previous_meeting: prev,
    summary: { total: 3, completed: 1, overdue: 1, not_started: 0, average_progress: 63 },
    decisions: [{ decision_id: "d", decision_no: "D-2026-031", decision_text: "اعتماد الخطة الدراسية المحدّثة وإبلاغ الأقسام.", agenda_title_ar: "الخطة الدراسية", tasks: [
      { id: "t1", action_no: "A-1", title_ar: "إبلاغ الأقسام بالخطة", status: "completed", progress_percent: 100, due_date: "2026-10-30", overdue: false, assignee_ar: "د. هدى" },
      { id: "t2", action_no: "A-2", title_ar: "تحديث دليل الطالب", status: "in_progress", progress_percent: 55, due_date: "2026-11-15", overdue: true, assignee_ar: "د. خالد" }] }] },
};
const withViews = (Story: () => React.JSX.Element) => {
  if (typeof window !== "undefined") {
    window.fetch = (async (_url: unknown, init?: RequestInit) => {
      const key = (JSON.parse(String(init?.body ?? "{}")).params?.p_item_key ?? "agenda_approval") as string;
      return Response.json({ data: views[key] ?? views.agenda_approval });
    }) as typeof fetch;
  }
  return <Story />;
};
const table = <CouncilTable compact seats={Array.from({ length: 12 }, (_, i) => ({ id: `s${i}`, userId: `u${i}`, name: `د. عضو ${i + 1}`, status: "present" as const, chair: i === 0, rapporteur: i === 1, roleLabel: i === 0 ? "الرئيس" : i === 1 ? "المقرر" : undefined }))}><p className="m-0 text-center font-bold">البند التالي</p></CouncilTable>;
const base = { meetingId: "m", canRun: true, activity: { pendingKey: null, error: null }, onOpen: () => undefined, onConfirm: () => undefined, aside: table };

export const جاهز_للفتح_للرئيس: Story = { args: { ...base, items: items(["done", "pending", "pending"]) } };
export const ينتظر_العضو: Story = { args: { ...base, canRun: false, items: items(["done", "pending", "pending"]) } };
export const جدول_الأعمال_قيد_المناقشة: Story = { decorators: [withViews], args: { ...base, items: items(["in_discussion"]) } };
export const متابعة_القرارات_قيد_المناقشة: Story = { decorators: [withViews], args: { ...base, items: items(["done", "done", "in_discussion"]) } };
export const تم_الإقرار: Story = { decorators: [withViews], args: { ...base, items: items(["done", "pending", "pending"]) } };

const svg = "data:image/svg+xml;utf8," + encodeURIComponent("<svg xmlns='http://www.w3.org/2000/svg' width='1200' height='800'><rect width='1200' height='800' fill='aliceblue'/><text x='600' y='400' font-size='64' text-anchor='middle' fill='steelblue'>محضر مصوَّر</text></svg>");
export const عارض_الصورة: StoryObj = { render: () => <div className="max-w-3xl"><FileViewer fileName="محضر.png" mimeType="image/png" src={svg} downloadUrl={svg} sizeLabel="1.2 ميجابايت" detail="رُفع في 7 ديسمبر 2026" /></div> };
export const عارض_ملف_Word: StoryObj = { render: () => <div className="max-w-3xl"><FileViewer fileName="محضر.docx" mimeType="application/vnd.openxmlformats-officedocument.wordprocessingml.document" src="/x" downloadUrl="/x" sizeLabel="300 كيلوبايت" /></div> };
