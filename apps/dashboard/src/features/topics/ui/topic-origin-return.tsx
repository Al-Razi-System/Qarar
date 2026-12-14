import Link from "next/link";
import { CornerDownLeft } from "lucide-react";
import { InlineMessage } from "@/shared/ui/inline-message";

export type TopicOriginReturnView = {
  returned: boolean;
  reason: string | null;
  returned_at: string | null;
  returned_from_unit_name_ar: string | null;
  origin_unit_name_ar: string | null;
  passed_unit_names: string[];
  replaced_by_topic_id: string | null;
  replaced_by_topic_no: string | null;
  can_resubmit: boolean;
  prefill: { title: string; description: string | null; unit_id: string | null; topic_type_version_id: string | null } | null;
  replaces_topic_id: string | null;
  replaces_topic_no: string | null;
  replaces_reason: string | null;
};

export function asTopicOriginReturn(value: unknown): TopicOriginReturnView | null {
  if (!value || typeof value !== "object") return null;
  const v = value as Partial<TopicOriginReturnView>;
  if (typeof v.returned !== "boolean") return null;
  return { ...v, passed_unit_names: Array.isArray(v.passed_unit_names) ? v.passed_unit_names : [] } as TopicOriginReturnView;
}

function day(value: string | null) {
  return value ? new Intl.DateTimeFormat("ar", { dateStyle: "long" }).format(new Date(value)) : "";
}

/** What a council's return means for this topic, and for the topic that replaces it. */
export function TopicOriginReturnNotice({ topicId, view }: { topicId: string; view: TopicOriginReturnView | null }) {
  if (!view || (!view.returned && !view.replaces_topic_id)) return null;
  return <div className="space-y-3">
    {view.returned && <InlineMessage tone="warning">
      <strong className="block">أعاد {view.returned_from_unit_name_ar ?? "المجلس"} هذا الموضوع {view.returned_at ? `في ${day(view.returned_at)}` : ""}</strong>
      <span className="mt-1 block">السبب: {view.reason}</span>
      {view.passed_unit_names.length > 0 && <span className="mt-1 block">نزل عبر: {view.passed_unit_names.join("، ثم ")}. أُضيفت ملحوظة الإعادة إلى محاضرها لتوقيع رئيس كل مجلس ومقرره.</span>}
      <span className="mt-1 block">أُغلق هذا الموضوع، ويُقدَّم من جديد كموضوع جديد بعد استيفاء المتطلبات.</span>
      {view.replaced_by_topic_id && <Link className="mt-2 inline-block font-bold text-q-primary underline" href={`/admin/topics/${view.replaced_by_topic_id}`}>قُدِّم بديلاً عنه الموضوع {view.replaced_by_topic_no}</Link>}
    </InlineMessage>}
    {view.can_resubmit && <Link href={`/admin/topics/new?replaces=${topicId}`} className="inline-flex min-h-11 items-center gap-2 rounded-q-control bg-q-primary px-4 text-q-ui font-bold text-q-on-primary"><CornerDownLeft size={16} />تقديمه من جديد كموضوع جديد</Link>}
    {view.replaces_topic_id && <InlineMessage tone="info">
      هذا الموضوع بديل عن الموضوع <Link className="font-bold underline" href={`/admin/topics/${view.replaces_topic_id}`}>{view.replaces_topic_no}</Link> الذي أعاده المجلس{view.replaces_reason ? ` للسبب: ${view.replaces_reason}` : ""}.
    </InlineMessage>}
  </div>;
}
