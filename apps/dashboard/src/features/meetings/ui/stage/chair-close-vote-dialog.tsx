"use client";

import { useState } from "react";
import { Button } from "@/shared/ui/button";
import { Dialog } from "@/shared/ui/dialog";
import { InlineMessage } from "@/shared/ui/inline-message";
import { TextArea } from "@/shared/ui/text-area";

export type ChairVoteChoice = "none" | "approve" | "reject" | "abstain";
export type ChairVoteAssignment = { user_id: string; vote: ChairVoteChoice };

const CHOICES: Array<{ value: ChairVoteChoice; label: string }> = [
  { value: "none", label: "لم يصوّت" },
  { value: "approve", label: "موافق" },
  { value: "reject", label: "غير موافق" },
  { value: "abstain", label: "ممتنع" },
];

type Props = {
  topicTitle: string;
  votedCount: number;
  /** The eligible members who have not voted. */
  waiting: Array<{ user_id: string; full_name_ar: string }>;
  busy: boolean;
  error?: string | null;
  onClose: () => void;
  /** Resolves true once the vote is closed; the dialog then closes. */
  onSubmit: (reason: string, assignments: ChairVoteAssignment[]) => Promise<boolean>;
};

const field = "min-h-11 rounded-q-control border border-q-border bg-q-surface px-3 font-sans text-q-ui text-q-text";

/**
 * The council chair closes a vote that some members never cast (owner decision, 21 December 2026). For each of them the
 * chair sets approve, reject or abstain, or leaves «did not vote». Every such vote is recorded as the chair's, and the
 * closure is kept on the council's record.
 */
export function ChairCloseVoteDialog({ topicTitle, votedCount, waiting, busy, error, onClose, onSubmit }: Props) {
  const [reason, setReason] = useState("");
  const [votes, setVotes] = useState<Record<string, ChairVoteChoice>>({});
  const clean = reason.trim();
  const valid = clean.length >= 10;
  const choiceOf = (id: string) => votes[id] ?? "none";
  function setAll(value: ChairVoteChoice) { setVotes(Object.fromEntries(waiting.map((person) => [person.user_id, value]))); }
  async function submit() {
    if (!valid || busy) return;
    if (await onSubmit(clean, waiting.map((person) => ({ user_id: person.user_id, vote: choiceOf(person.user_id) })))) onClose();
  }
  return (
    <Dialog
      title="إغلاق التصويت قبل اكتمال الأصوات"
      description={`صوّت ${votedCount} من الأعضاء على «${topicTitle}»، ولم يصوّت ${waiting.length}. حدّد ما يُسجَّل لكل منهم، ثم اكتب سبب الإغلاق.`}
      onClose={onClose}
      closeDisabled={busy}
      footer={<>
        {error && <InlineMessage tone="error" className="w-full">{error}</InlineMessage>}
        <Button variant="ghost" onClick={onClose} disabled={busy}>إلغاء</Button>
        <Button onClick={() => void submit()} disabled={!valid} pending={busy} pendingLabel="جارٍ الإغلاق…">إغلاق التصويت واحتساب النتيجة</Button>
      </>}
    >
      <InlineMessage tone="warning">
        يُسجَّل الصوت الذي تحدده باسمك لا باسم العضو، ويُذكر هذا الإغلاق وسببه في سجل المجلس. من تتركه «لم يصوّت» لا يُحتسب في النتيجة.
      </InlineMessage>
      <div className="flex flex-wrap items-center gap-2">
        <span className="text-q-ui font-bold text-q-text">للجميع:</span>
        {CHOICES.map((choice) => <Button key={choice.value} size="md" variant="secondary" disabled={busy} onClick={() => setAll(choice.value)}>{choice.label}</Button>)}
      </div>
      <ul className="m-0 grid list-none gap-2 p-0" aria-label="من لم يصوّت">
        {waiting.map((person) => (
          <li key={person.user_id} className="flex flex-wrap items-center justify-between gap-2 rounded-q-control border border-q-border bg-q-surface-2 px-3 py-2">
            <span className="text-q-ui font-bold text-q-text">{person.full_name_ar}</span>
            <select aria-label={`صوت ${person.full_name_ar}`} className={field} value={choiceOf(person.user_id)} disabled={busy}
              onChange={(event) => setVotes((current) => ({ ...current, [person.user_id]: event.target.value as ChairVoteChoice }))}>
              {CHOICES.map((choice) => <option key={choice.value} value={choice.value}>{choice.label}</option>)}
            </select>
          </li>
        ))}
      </ul>
      <TextArea label="سبب إغلاق التصويت قبل اكتمال الأصوات" value={reason} rows={3} disabled={busy}
        onChange={(event) => setReason(event.target.value)} placeholder="مثال: غادر بعض الأعضاء القاعة قبل التصويت"
        hint={valid ? undefined : "عشرة أحرف على الأقل. يظهر السبب في سجل المجلس."} />
    </Dialog>
  );
}
