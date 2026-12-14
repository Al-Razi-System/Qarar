"use client";

import { useState } from "react";
import { CircleDot } from "lucide-react";
import { Button } from "@/shared/ui/button";
import { Dialog } from "@/shared/ui/dialog";
import { InlineMessage } from "@/shared/ui/inline-message";

export type LiveTopicInput = { requestId: string; title: string; description: string; requiresVoting: boolean };

/**
 * A topic the council raises while the meeting runs. It joins «ما يستجد من أعمال» and follows the usual discussion and vote.
 * `beforeApproval` tells the chair the topic is entering the agenda the council is about to approve.
 */
export function LiveTopicDialog({ beforeApproval, pending, error, onClose, onSubmit }: {
  beforeApproval: boolean;
  pending: boolean;
  error: string | null;
  onClose: () => void;
  onSubmit: (input: LiveTopicInput) => void;
}) {
  const [requestId] = useState(() => crypto.randomUUID());
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [requiresVoting, setRequiresVoting] = useState(false);
  const valid = title.trim().length >= 5;
  return <Dialog
    title="إضافة موضوع إلى «ما يستجد من أعمال»"
    description={beforeApproval ? "يدخل الموضوع جدول الأعمال قبل إقراره، ويُقرّ المجلس الجدول كاملاً بما فيه هذا الموضوع." : "يُناقش الموضوع بعد بنود الجدول، ويُدوَّن في المحضر ضمن «ما يستجد من أعمال»."}
    size="lg"
    scrollContent
    closeDisabled={pending}
    onClose={onClose}
    footer={<>
      <Button variant="secondary" disabled={pending} onClick={onClose}>إلغاء</Button>
      <Button pending={pending} pendingLabel="جارٍ الإضافة…" disabled={!valid} onClick={() => onSubmit({ requestId, title: title.trim(), description: description.trim(), requiresVoting })}>إضافة الموضوع</Button>
    </>}
  >
    {error && <InlineMessage tone="error">{error}</InlineMessage>}
    <label className="grid gap-2 text-q-ui font-bold text-q-text">عنوان الموضوع
      <input aria-label="عنوان الموضوع" autoFocus value={title} onChange={(event) => setTitle(event.target.value)} maxLength={300} className="min-h-11 rounded-q-control border border-q-border bg-q-surface px-3 font-normal outline-none focus:border-q-primary" />
      <span className="text-q-caption font-normal text-q-text-2">خمسة أحرف على الأقل · {title.length}/300</span>
    </label>
    <label className="grid gap-2 text-q-ui font-bold text-q-text">وصف الموضوع
      <textarea aria-label="وصف الموضوع" value={description} onChange={(event) => setDescription(event.target.value)} maxLength={10000} className="min-h-28 resize-y rounded-q-control border border-q-border bg-q-surface p-3 font-normal leading-7 outline-none focus:border-q-primary" />
    </label>
    <label className="flex cursor-pointer items-start gap-3 rounded-q-card border border-q-border bg-q-surface p-4">
      <input type="checkbox" checked={requiresVoting} onChange={(event) => setRequiresVoting(event.target.checked)} aria-label="يتطلب تصويت المجلس" className="mt-1 h-5 w-5 accent-q-primary" />
      <span className="min-w-0"><strong className="flex items-center gap-2 text-q-ui text-q-text"><CircleDot size={18} aria-hidden="true" />يتطلب تصويت المجلس</strong><span className="mt-1 block text-q-caption leading-6 text-q-text-2">اتركه غير محدد إذا كان الموضوع للإحاطة أو المناقشة فقط.</span></span>
    </label>
  </Dialog>;
}
