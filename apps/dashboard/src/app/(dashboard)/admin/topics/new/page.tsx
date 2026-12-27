import { Card } from "@/shared/ui/card";
import { TypedTopicCreator } from "@/features/topics/ui/typed-topic-creator";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export default async function NewTopicPage({ searchParams }: { searchParams: Promise<{ [key: string]: string | string[] | undefined }> }) {
  const { replaces, draft } = await searchParams;
  const replacesTopicId = typeof replaces === "string" && UUID.test(replaces) ? replaces : undefined;
  const initialDraftId = typeof draft === "string" && UUID.test(draft) ? draft : undefined;
  return <div className="mx-auto max-w-5xl space-y-6 text-q-text"><Card className="p-6 sm:p-8"><h1 className="text-q-h1 font-bold">{replacesTopicId ? "تقديم الموضوع من جديد" : "تقديم موضوع"}</h1><p className="mt-2 text-q-ui text-q-text-2">اختر المجلس وتصنيف الموضوع، ثم اكتب تفاصيل طلبك. ستجد التعليمات ومسار المعالجة هنا قبل التقديم.</p></Card><TypedTopicCreator replacesTopicId={replacesTopicId} initialDraftId={initialDraftId} /></div>;
}
