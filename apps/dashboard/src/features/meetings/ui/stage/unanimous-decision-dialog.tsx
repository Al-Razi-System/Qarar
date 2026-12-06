"use client";

import { useState } from "react";
import { SegmentedControl } from "@/shared/ui/segmented-control";
import { ReasonDialog } from "./reason-dialog";

export type UnanimousOutcome = "approved" | "rejected";

type Props = {
  topicTitle: string;
  /** How many verified members are present now; the declaration freezes this number in the record. */
  presentCount: number;
  busy: boolean;
  /** The server's answer to the last attempt, shown beside the action. */
  error?: string | null;
  onClose: () => void;
  /** Resolves true when the consensus was recorded; the dialog then closes. */
  onSubmit: (outcome: UnanimousOutcome, reason: string) => Promise<boolean>;
};

/**
 * The chair's confirmation before a consensus, for or against, is recorded in place of a vote. It is also the
 * objection window: nothing is recorded until the chair confirms, and the vote stays available.
 */
export function UnanimousDecisionDialog({ topicTitle, presentCount, busy, error, onClose, onSubmit }: Props) {
  const [outcome, setOutcome] = useState<UnanimousOutcome>("approved");
  return (
    <ReasonDialog
      title="تسجيل قرار بالإجماع"
      description={`تسجّل باسمك رئيساً للمجلس أن جميع الحاضرين (${presentCount}) أجمعوا على ${outcome === "approved" ? "الموافقة على" : "رفض"} «${topicTitle}». لا تُسجَّل أصوات بأسماء الأعضاء، ويُحسم البند ويتحرك مساره، ولا يمكن التراجع بعد التسجيل. إن كان لأحد الحاضرين اعتراض فأغلق هذه النافذة واختر فتح التصويت للأعضاء.`}
      label="سبب تسجيل الإجماع"
      initialValue="أجمع جميع الحاضرين على هذا القرار"
      confirmLabel="تسجيل القرار بالإجماع"
      busy={busy}
      error={error}
      onClose={onClose}
      onSubmit={(reason) => onSubmit(outcome, reason)}
    >
      <SegmentedControl
        label="نتيجة الإجماع"
        value={outcome}
        onChange={setOutcome}
        disabled={busy}
        options={[{ value: "approved", label: "موافقة بالإجماع" }, { value: "rejected", label: "رفض بالإجماع" }]}
      />
    </ReasonDialog>
  );
}
