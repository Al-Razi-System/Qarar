"use client";
import { Button } from "@/shared/ui/button";

import { useCallback, useDeferredValue, useEffect, useEffectEvent, useState } from "react";
import { useRouter } from "next/navigation";
import Link from "next/link";
import { AlertCircle, Check, FileCheck2, Forward, Inbox, Plus, Search, SlidersHorizontal, X } from "lucide-react";
import { topicsRpc } from "../api/topics-client";
import type { ReviewAction, Topic, TopicDetail } from "../model/topic-view";
import { TopicActionDialog } from "./topic-action-dialog";
import { TopicList } from "./topic-list";
import { TopicSummaryPanel } from "./topic-summary-panel";

type Notice = { kind: "success" | "error"; text: string };
type GovernanceUnit = { id: string; name_ar: string };
type ReviewResult = { status?: string; updated_at?: string };
type PriorRouteSummary = { topic_id: string; status: string; missing_evidence_count: number };

const reviewStatusOptions = [
  ["", "جميع الحالات النشطة"], ["new", "بانتظار المراجعة"],
  ["under_review", "قيد المراجعة"], ["deferred", "مؤجل"],
] as const;
const myStatusOptions = [
  ["", "جميع الحالات"], ["new", "بانتظار المراجعة"],
  ["under_review", "قيد المراجعة"], ["returned", "مطلوب استكمال"],
  ["approved", "معتمد للمسار"], ["rejected", "مرفوض"],
  ["deferred", "مؤجل"], ["listed", "مدرج في اجتماع"], ["closed", "مغلق"],
] as const;
const priorityOptions = [
  ["", "كل الأولويات"], ["urgent", "عاجلة"], ["high", "عالية"],
  ["medium", "متوسطة"], ["low", "منخفضة"],
] as const;

const TOPICS_PAGE_SIZE = 20;

export function TopicsWorkspace({ initialQuery = "", initialTab = "mine", canCreate = false }: { initialQuery?: string; initialTab?: "mine" | "review"; canCreate?: boolean }) {
  const router = useRouter();
  const [tab, setTab] = useState<"mine" | "review">(initialTab);
  const [query, setQuery] = useState(initialQuery);
  const deferredQuery = useDeferredValue(query);
  const [statusFilter, setStatusFilter] = useState("");
  const [priorityFilter, setPriorityFilter] = useState("");
  const [topics, setTopics] = useState<Topic[]>([]);
  const [total, setTotal] = useState(0);
  const [page, setPage] = useState(0);
  const [loading, setLoading] = useState(true);
  const [notice, setNotice] = useState<Notice | null>(null);
  const [selected, setSelected] = useState<TopicDetail | null>(null);
  const [detailLoading, setDetailLoading] = useState(false);
  const [actionBusy, setActionBusy] = useState(false);
  const [reviewDialog, setReviewDialog] = useState<"reject" | "return" | null>(null);
  const [reviewReason, setReviewReason] = useState("");
  const [referModal, setReferModal] = useState(false);
  const [referUnit, setReferUnit] = useState("");
  const [referReason, setReferReason] = useState("");
  const [referUnits, setReferUnits] = useState<GovernanceUnit[]>([]);
  const [referUnitsLoading, setReferUnitsLoading] = useState(false);

  const loadTopics = useCallback(async () => {
    setLoading(true);
    try {
      const contract = tab === "mine" ? "search_my_topics" : "search_topic_review_queue";
      const params: Record<string, unknown> = {
        p_query: deferredQuery.trim() || null,
        p_status: statusFilter || null,
        p_priority: priorityFilter || null,
        p_limit: TOPICS_PAGE_SIZE,
        p_offset: page * TOPICS_PAGE_SIZE,
      };
      if (tab === "review") {
        params.p_category_id = null;
        params.p_governance_unit_id = null;
      }
      const result = await topicsRpc<{ items: Topic[]; total: number }>(contract, params);
      const items = result.items ?? [];
      const summaries = items.length
        ? await topicsRpc<PriorRouteSummary[]>("get_topic_prior_route_summaries", { p_topic_ids: items.map((topic) => topic.id) })
        : [];
      const summariesByTopic = new Map(summaries.map((summary) => [summary.topic_id, summary]));
      setTopics(items.map((topic) => {
        const summary = summariesByTopic.get(topic.id);
        return summary ? { ...topic, prior_route_status: summary.status, prior_route_missing_evidence_count: summary.missing_evidence_count } : topic;
      }));
      setTotal(result.total ?? 0);
      // A page beyond the end (after topics left the list) falls back to the last page that has topics.
      const lastPage = Math.max(0, Math.ceil((result.total ?? 0) / TOPICS_PAGE_SIZE) - 1);
      if (page > lastPage) setPage(lastPage);
    } catch (error) {
      setTopics([]);
      setTotal(0);
      setNotice({ kind: "error", text: error instanceof Error ? error.message : "تعذر تحميل الموضوعات." });
    } finally {
      setLoading(false);
    }
  }, [deferredQuery, page, priorityFilter, statusFilter, tab]);

  useEffect(() => {
    const task = window.setTimeout(() => { void loadTopics(); }, 0);
    return () => window.clearTimeout(task);
  }, [loadTopics]);

  const refreshTopicsOnReturn = useEffectEvent(() => {
    void loadTopics();
    if (selected?.id) void openDetail(selected.id);
  });
  useEffect(() => {
    const refresh = () => refreshTopicsOnReturn();
    const refreshVisible = () => { if (document.visibilityState === "visible") refreshTopicsOnReturn(); };
    window.addEventListener("focus", refresh);
    document.addEventListener("visibilitychange", refreshVisible);
    return () => {
      window.removeEventListener("focus", refresh);
      document.removeEventListener("visibilitychange", refreshVisible);
    };
  }, []);

  function changeTab(next: "mine" | "review") {
    setTab(next);
    setPage(0);
    setStatusFilter("");
    setSelected(null);
    setNotice(null);
  }

  async function openDetail(topicId: string) {
    setDetailLoading(true);
    try {
      setSelected(await topicsRpc<TopicDetail>("get_topic_detail", { p_topic_id: topicId }));
    } catch (error) {
      setNotice({ kind: "error", text: error instanceof Error ? error.message : "تعذر تحميل تفاصيل الموضوع." });
    } finally {
      setDetailLoading(false);
    }
  }

  async function reviewTopic(action: ReviewAction, reason?: string) {
    if (!selected || actionBusy) return;
    setActionBusy(true);
    setNotice(null);
    try {
      await topicsRpc<ReviewResult>("review_topic", {
        p_topic_id: selected.id,
        p_action: action,
        p_reason: reason?.trim() || null,
        p_expected_updated_at: selected.updated_at ?? null,
      });
      const successText = action === "approve"
        ? "تم اعتماد الموضوع وأصبح جاهزاً للمرحلة التالية."
        : action === "reject"
          ? "تم رفض الموضوع وتوثيق السبب في سجل الحالة."
          : "تم إرسال طلب الاستكمال إلى مقدم الموضوع وإزالته من قائمة المراجعة.";
      setSelected(null);
      setReviewDialog(null);
      setReviewReason("");
      await loadTopics();
      setNotice({ kind: "success", text: successText });
    } catch (error) {
      setNotice({ kind: "error", text: error instanceof Error ? error.message : "تعذر تنفيذ إجراء المراجعة." });
      if (selected) await openDetail(selected.id);
    } finally {
      setActionBusy(false);
    }
  }

  function requestReview(action: ReviewAction) {
    if (action === "approve") {
      void reviewTopic("approve");
      return;
    }
    setReviewReason("");
    setReviewDialog(action);
  }

  async function openReferDialog() {
    setReferModal(true);
    setReferUnit("");
    setReferReason("");
    setReferUnitsLoading(true);
    try {
      const references = await topicsRpc<{ governance_units?: GovernanceUnit[] }>("get_topic_form_options");
      setReferUnits(references.governance_units ?? []);
    } catch (error) {
      setReferUnits([]);
      setNotice({ kind: "error", text: error instanceof Error ? error.message : "تعذر تحميل الجهات المتاحة للإحالة." });
    } finally {
      setReferUnitsLoading(false);
    }
  }

  async function referTopic() {
    if (!selected || !referUnit || referReason.trim().length < 5) return;
    setActionBusy(true);
    setNotice(null);
    try {
      await topicsRpc("refer_topic", {
        p_topic_id: selected.id,
        p_to_unit_id: referUnit,
        p_reason: referReason.trim(),
        p_expected_updated_at: selected.updated_at ?? null,
      });
      setReferModal(false);
      setSelected(null);
      await loadTopics();
      setNotice({ kind: "success", text: "تمت إحالة الموضوع إلى الجهة المختارة وتوثيق الإجراء." });
    } catch (error) {
      setNotice({ kind: "error", text: error instanceof Error ? error.message : "تعذر إحالة الموضوع." });
    } finally {
      setActionBusy(false);
    }
  }

  const statusOptions = tab === "review" ? reviewStatusOptions : myStatusOptions;

  return <div className="space-y-5">
    {notice && <div role="status" className={`flex items-start gap-3 rounded-q-control border px-4 py-3 text-q-caption font-bold  ${notice.kind === "success" ? "border-q-success bg-q-success-soft text-q-success" : "border-q-danger bg-q-danger-soft text-q-danger"}`}>
      {notice.kind === "success" ? <Check className="mt-0.5 shrink-0" size={16} /> : <AlertCircle className="mt-0.5 shrink-0" size={16} />}<span className="leading-6">{notice.text}</span>
      <Button variant="ghost" type="submit" aria-label="إغلاق الإشعار" onClick={() => setNotice(null)} className="mr-auto grid h-7 w-7 shrink-0 place-items-center rounded-q-control "><X size={14} /></Button>
    </div>}

    <section className="rounded-q-control border border-q-border bg-q-surface p-3 ">
      <div className="flex flex-wrap items-center gap-2">
        {canCreate && <Link href="/admin/topics/new" className="inline-flex min-h-11 items-center gap-2 rounded-q-control bg-q-primary px-5 py-3 text-q-ui font-bold text-q-on-primary"><Plus size={16} /> إنشاء موضوع</Link>}
        <Button variant="ghost" type="submit" onClick={() => changeTab("mine")} className={`flex h-11 items-center gap-2 rounded-q-control px-4 text-q-caption font-bold transition ${tab === "mine" ? "bg-q-primary text-q-on-primary" : "text-q-link hover:bg-q-surface-2"}`}><Inbox size={15} /> موضوعاتي</Button>
        <Button variant="ghost" type="submit" onClick={() => changeTab("review")} className={`flex h-11 items-center gap-2 rounded-q-control px-4 text-q-caption font-bold transition ${tab === "review" ? "bg-q-primary text-q-on-primary" : "text-q-link hover:bg-q-surface-2"}`}><FileCheck2 size={15} /> قائمة المراجعة</Button>
        <div className="grid w-full gap-2 sm:mr-auto sm:flex sm:w-auto sm:flex-wrap sm:items-center">
          <div className="relative"><Search size={15} className="absolute right-3 top-1/2 -translate-y-1/2 text-q-text-2" /><input value={query} onChange={(event) => { setQuery(event.target.value); setPage(0); }} placeholder="ابحث بالرقم أو العنوان..." className="h-11 w-full rounded-q-control sm:w-64 border border-q-border bg-q-surface-2 pr-9 pl-3 text-q-caption outline-none focus:border-q-primary focus:bg-q-surface" /></div>
          <label className="relative"><SlidersHorizontal size={14} className="pointer-events-none absolute right-3 top-1/2 -translate-y-1/2 text-q-text-2" /><select aria-label="تصفية حسب الحالة" value={statusFilter} onChange={(event) => { setStatusFilter(event.target.value); setPage(0); }} className="h-11 w-full appearance-none sm:w-auto sm:min-w-40 rounded-q-control border border-q-border bg-q-surface pr-9 pl-7 text-q-caption font-bold text-q-link outline-none focus:border-q-primary">{statusOptions.map(([value, label]) => <option key={value} value={value}>{label}</option>)}</select></label>
          <select aria-label="تصفية حسب الأولوية" value={priorityFilter} onChange={(event) => { setPriorityFilter(event.target.value); setPage(0); }} className="h-11 w-full rounded-q-control border border-q-border bg-q-surface px-3 text-q-caption font-bold text-q-link outline-none focus:border-q-primary sm:w-auto sm:min-w-36">{priorityOptions.map(([value, label]) => <option key={value} value={value}>{label}</option>)}</select>
        </div>
      </div>
    </section>

    <div className="grid items-start gap-5 xl:grid-cols-[minmax(0,1fr)_minmax(390px,.62fr)]">
      <TopicList topics={topics} total={total} page={page} pageSize={TOPICS_PAGE_SIZE} onPageChange={setPage} loading={loading} selectedId={selected?.id} title={tab === "mine" ? "موضوعاتي" : "الموضوعات المطلوب مراجعتها"} onSelect={(id) => void openDetail(id)} />
      <TopicSummaryPanel topic={selected} loading={detailLoading} reviewMode={tab === "review"} busy={actionBusy} onReview={requestReview} onRefer={() => void openReferDialog()} onOpenDetails={() => selected && router.push(`/admin/topics/${selected.id}`)} />
    </div>

    <TopicActionDialog action={reviewDialog} topic={selected} reason={reviewReason} busy={actionBusy} onReasonChange={setReviewReason} onClose={() => setReviewDialog(null)} onConfirm={() => reviewDialog && void reviewTopic(reviewDialog, reviewReason)} />

    {referModal && <div className="fixed inset-0 z-50 grid place-items-center overflow-y-auto bg-q-scrim p-4 backdrop-blur-sm"><section role="dialog" aria-modal="true" aria-labelledby="refer-topic-title" className="w-full max-w-lg overflow-hidden rounded-q-control bg-q-surface shadow-2xl">
      <header className="flex items-start gap-3 border-b border-q-border bg-q-surface-2 p-6"><span className="grid h-11 w-11 place-items-center rounded-q-control bg-q-surface-2 text-q-primary"><Forward size={19} /></span><div><h2 id="refer-topic-title" className="text-q-body font-bold text-q-text">إحالة الموضوع</h2><p className="mt-1 text-q-caption text-q-text-3">اختر الجهة المختصة ووثّق سبب الإحالة.</p></div></header>
      <div className="space-y-4 p-6"><label className="block"><span className="mb-2 block text-q-caption font-bold text-q-link">الجهة المحال إليها *</span><select value={referUnit} onChange={(event) => setReferUnit(event.target.value)} disabled={referUnitsLoading} className="h-11 w-full rounded-q-control border border-q-border bg-q-surface px-3 text-q-caption outline-none focus:border-q-primary"><option value="">{referUnitsLoading ? "جارٍ تحميل الجهات..." : "اختر الجهة أو المجلس"}</option>{referUnits.map((unit) => <option key={unit.id} value={unit.id}>{unit.name_ar}</option>)}</select></label>
      <label className="block"><span className="mb-2 block text-q-caption font-bold text-q-link">سبب الإحالة *</span><textarea value={referReason} onChange={(event) => setReferReason(event.target.value)} rows={3} maxLength={2000} placeholder="اشرح سبب الإحالة واختصاص الجهة..." className="w-full rounded-q-control border border-q-border p-3 text-q-caption leading-6 outline-none focus:border-q-primary" /><span className="mt-1 block text-q-caption text-q-text-2">الحد الأدنى 5 أحرف.</span></label></div>
      <footer className="flex justify-end gap-2 border-t border-q-border bg-q-surface-2 p-4"><Button variant="secondary" type="submit" onClick={() => setReferModal(false)} disabled={actionBusy} className="h-10 rounded-q-control border px-5 font-bold ">إلغاء</Button><Button variant="primary" type="submit" onClick={() => void referTopic()} disabled={actionBusy || !referUnit || referReason.trim().length < 5} className="h-10 rounded-q-control px-5 font-bold disabled:opacity-45">{actionBusy ? "جارٍ الإحالة..." : "تأكيد الإحالة"}</Button></footer>
    </section></div>}

  </div>;
}
