"use client";

import { useEffect, useState } from "react";
import { Check, CircleDot, Search } from "lucide-react";
import { Button } from "@/shared/ui/button";
import { Dialog } from "@/shared/ui/dialog";
import { InlineMessage } from "@/shared/ui/inline-message";
import { SegmentedControl } from "@/shared/ui/segmented-control";
import { cn } from "@/shared/lib/utils";

export type EligibleTopic = { id: string; topic_no: string; title_ar: string; current_step?: string | null };
export type LiveTopicInput =
  | { kind: "direct"; requestId: string; title: string; description: string; requiresVoting: boolean }
  | { kind: "governed"; topicId: string };

type Kind = LiveTopicInput["kind"];

/** The eligible governed topics: searched as the chair types, so the list stays short. */
function GovernedPicker({ onSearch, picked, onPick, disabled }: {
  onSearch: (query: string) => Promise<EligibleTopic[]>;
  picked: string | null;
  onPick: (id: string) => void;
  disabled: boolean;
}) {
  const [query, setQuery] = useState("");
  const [state, setState] = useState<{ items: EligibleTopic[] | null; error: string | null }>({ items: null, error: null });
  useEffect(() => {
    let current = true;
    const timer = setTimeout(() => {
      onSearch(query.trim())
        .then((items) => { if (current) setState({ items, error: null }); })
        .catch((error: unknown) => { if (current) setState({ items: [], error: error instanceof Error ? error.message : "تعذر تحميل المواضيع المؤهلة." }); });
    }, query ? 300 : 0);
    return () => { current = false; clearTimeout(timer); };
  }, [query, onSearch]);
  return <div className="grid gap-3">
    <label className="relative grid gap-2 text-q-ui font-bold text-q-text">ابحث في المواضيع المؤهلة
      <Search size={16} aria-hidden="true" className="pointer-events-none absolute bottom-3.5 start-3 text-q-text-2" />
      <input aria-label="ابحث في المواضيع المؤهلة" value={query} disabled={disabled} onChange={(event) => setQuery(event.target.value)} placeholder="رقم الموضوع أو عنوانه" className="min-h-11 rounded-q-control border border-q-border bg-q-surface ps-9 pe-3 font-normal outline-none focus:border-q-primary" />
    </label>
    {state.error && <InlineMessage tone="error">{state.error}</InlineMessage>}
    {state.items === null && <p role="status" className="m-0 text-q-ui text-q-text-2">جارٍ تحميل المواضيع المؤهلة…</p>}
    {state.items?.length === 0 && !state.error && <p className="m-0 rounded-q-control bg-q-surface-2 p-3 text-q-ui text-q-text-2">لا توجد مواضيع مؤهلة في اختصاص هذا المجلس{query ? " تطابق البحث" : ""}. الموضوع المؤهل هو المعتمد أو الواصل إلى خطوة هذا المجلس في مساره.</p>}
    {state.items && state.items.length > 0 && <ul role="listbox" aria-label="المواضيع المؤهلة" className="m-0 grid max-h-72 list-none gap-2 overflow-y-auto p-0">
      {state.items.map((topic) => {
        const selected = topic.id === picked;
        return <li key={topic.id} role="option" aria-selected={selected}>
          <button type="button" disabled={disabled} onClick={() => onPick(topic.id)} className={cn("flex w-full cursor-pointer items-start gap-3 rounded-q-control border px-3 py-2 text-start font-sans", selected ? "border-q-primary bg-q-info-soft" : "border-q-border bg-q-surface hover:border-q-primary")}>
            <span className={cn("mt-0.5 grid h-5 w-5 shrink-0 place-items-center rounded-full border", selected ? "border-q-primary bg-q-primary text-q-on-primary" : "border-q-border")}>{selected && <Check size={12} aria-hidden="true" />}</span>
            <span className="min-w-0"><strong className="block text-q-ui text-q-text">{topic.title_ar}</strong><span className="text-q-caption text-q-text-2">{topic.topic_no}{topic.current_step ? ` · ${topic.current_step}` : ""}</span></span>
          </button>
        </li>;
      })}
    </ul>}
  </div>;
}

/**
 * A topic the council takes up while the meeting runs, under «ما يستجد من أعمال»: either a governed topic the council
 * already holds, picked from the eligible list, or a direct topic written here. Both follow the usual discussion and vote.
 * `beforeApproval` tells the chair the topic is entering the agenda the council is about to approve.
 */
export function LiveTopicDialog({ beforeApproval, pending, error, onClose, onSubmit, onSearch }: {
  beforeApproval: boolean;
  pending: boolean;
  error: string | null;
  onClose: () => void;
  onSubmit: (input: LiveTopicInput) => void;
  onSearch: (query: string) => Promise<EligibleTopic[]>;
}) {
  const [kind, setKind] = useState<Kind>("governed");
  const [requestId] = useState(() => crypto.randomUUID());
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [requiresVoting, setRequiresVoting] = useState(false);
  const [picked, setPicked] = useState<string | null>(null);
  const valid = kind === "governed" ? Boolean(picked) : title.trim().length >= 5;
  const submit = () => onSubmit(kind === "governed" && picked
    ? { kind: "governed", topicId: picked }
    : { kind: "direct", requestId, title: title.trim(), description: description.trim(), requiresVoting });
  return <Dialog
    title="إضافة موضوع إلى «ما يستجد من أعمال»"
    description={beforeApproval ? "يدخل الموضوع جدول الأعمال قبل إقراره، ويُقرّ المجلس الجدول كاملاً بما فيه هذا الموضوع." : "يُناقش الموضوع بعد بنود الجدول، ويُدوَّن في المحضر ضمن «ما يستجد من أعمال»."}
    size="lg"
    scrollContent
    closeDisabled={pending}
    onClose={onClose}
    footer={<>
      <Button variant="secondary" disabled={pending} onClick={onClose}>إلغاء</Button>
      <Button pending={pending} pendingLabel="جارٍ الإضافة…" disabled={!valid} onClick={submit}>إضافة الموضوع</Button>
    </>}
  >
    {error && <InlineMessage tone="error">{error}</InlineMessage>}
    <SegmentedControl
      label="نوع الموضوع"
      value={kind}
      onChange={setKind}
      disabled={pending}
      options={[{ value: "governed", label: "موضوع محوكم من النظام" }, { value: "direct", label: "موضوع مباشر" }]}
    />
    {kind === "governed"
      ? <>
        <p className="m-0 text-q-caption leading-6 text-q-text-2">موضوع مسجّل في النظام يسير في مساره، ويُكمل مساره بقرار المجلس فيه.</p>
        <GovernedPicker onSearch={onSearch} picked={picked} onPick={setPicked} disabled={pending} />
      </>
      : <>
        <p className="m-0 text-q-caption leading-6 text-q-text-2">موضوع يخص هذا الاجتماع وحده، بلا مسار مجالس، ويُنشأ رقمه تلقائياً.</p>
        <label className="grid gap-2 text-q-ui font-bold text-q-text">عنوان الموضوع
          <input aria-label="عنوان الموضوع" value={title} onChange={(event) => setTitle(event.target.value)} maxLength={300} className="min-h-11 rounded-q-control border border-q-border bg-q-surface px-3 font-normal outline-none focus:border-q-primary" />
          <span className="text-q-caption font-normal text-q-text-2">خمسة أحرف على الأقل · {title.length}/300</span>
        </label>
        <label className="grid gap-2 text-q-ui font-bold text-q-text">وصف الموضوع
          <textarea aria-label="وصف الموضوع" value={description} onChange={(event) => setDescription(event.target.value)} maxLength={10000} className="min-h-28 resize-y rounded-q-control border border-q-border bg-q-surface p-3 font-normal leading-7 outline-none focus:border-q-primary" />
        </label>
        <label className="flex cursor-pointer items-start gap-3 rounded-q-card border border-q-border bg-q-surface p-4">
          <input type="checkbox" checked={requiresVoting} onChange={(event) => setRequiresVoting(event.target.checked)} aria-label="يتطلب تصويت المجلس" className="mt-1 h-5 w-5 accent-q-primary" />
          <span className="min-w-0"><strong className="flex items-center gap-2 text-q-ui text-q-text"><CircleDot size={18} aria-hidden="true" />يتطلب تصويت المجلس</strong><span className="mt-1 block text-q-caption leading-6 text-q-text-2">اتركه غير محدد إذا كان الموضوع للإحاطة أو المناقشة فقط.</span></span>
        </label>
      </>}
  </Dialog>;
}
