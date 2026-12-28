"use client";
import { useState } from "react";
import { ArrowDownToLine, ShieldX } from "lucide-react";
import { Button } from "@/shared/ui/button";
import { Dialog } from "@/shared/ui/dialog";
import { InlineMessage } from "@/shared/ui/inline-message";
import { cn } from "@/shared/lib/utils";

export type PendingRejectedVoteResolution = {
  voting_round_id: string;
  topic_title: string;
  destination_unit_name_ar: string;
  origin_unit_name_ar?: string | null;
  has_lower_councils?: boolean;
  suggested_resolution?: Resolution;
  expected_version: number;
};

export type Resolution = "final_reject" | "return_to_origin";

export function RejectedVoteResolutionDialog({
  item,
  pending,
  error,
  onSubmit,
}: {
  item: PendingRejectedVoteResolution;
  pending: boolean;
  error: string | null;
  onSubmit: (resolution: Resolution, reason: string) => void;
}) {
  const [resolution, setResolution] = useState<Resolution>(item.suggested_resolution ?? "final_reject");
  const [reason, setReason] = useState("");
  const valid = resolution === "final_reject" || reason.trim().length >= 10;
  const lower = item.has_lower_councils !== false;
  const origin = item.origin_unit_name_ar || "المجلس الأول";

  return (
    <Dialog
      title="حسم نتيجة عدم الموافقة"
      description={`انتهى تصويت «${item.topic_title}» بعدم الموافقة. يحدد رئيس المجلس أو مقرره الآن الأثر الرسمي على المسار.`}
      onClose={() => undefined}
      closeDisabled
      footer={(
        <>
          {error && <InlineMessage tone="error" className="me-auto">{error}</InlineMessage>}
          <Button
            pending={pending}
            pendingLabel="جارٍ توثيق القرار…"
            disabled={!valid}
            onClick={() => onSubmit(resolution, resolution === "final_reject" ? "" : reason.trim())}
          >
            تأكيد القرار
          </Button>
        </>
      )}
    >
      <InlineMessage tone="warning">
        لن يُغلق البند أو الجلسة قبل اختيار أحد الخيارين. سيظهر القرار في المحضر ورحلة الموضوع.
      </InlineMessage>
      <div className="grid gap-3 sm:grid-cols-2">
        <Button variant="ghost"
          type="button"
          aria-pressed={resolution === "final_reject"}
          onClick={() => setResolution("final_reject")}
          className={cn(
            "h-auto w-full flex-col items-start justify-start gap-0 whitespace-normal rounded-q-card border p-4 text-start font-normal transition",
            resolution === "final_reject"
              ? "border-q-danger bg-q-danger-soft"
              : "border-q-border bg-q-surface hover:bg-q-surface-2",
          )}
        >
          <ShieldX className="text-q-danger" />
          <strong className="mt-3 block text-q-body text-q-text">إنهاء الموضوع بالرفض</strong>
          <span className="mt-1 block text-q-caption leading-6 text-q-text-2">
            يُغلق الموضوع نهائياً ولا ينزل لأي مجلس.
          </span>
        </Button>
        <Button variant="ghost"
          type="button"
          aria-pressed={resolution === "return_to_origin"}
          onClick={() => setResolution("return_to_origin")}
          className={cn(
            "h-auto w-full flex-col items-start justify-start gap-0 whitespace-normal rounded-q-card border p-4 text-start font-normal transition",
            resolution === "return_to_origin"
              ? "border-q-warning bg-q-warning-soft"
              : "border-q-border bg-q-surface hover:bg-q-surface-2",
          )}
        >
          <ArrowDownToLine className="text-q-warning" />
          <strong className="mt-3 block text-q-body text-q-text">
            {lower ? `إعادته للمجلس الأدنى حتى ${origin}` : "إعادته لمقدّم الموضوع"}
          </strong>
          <span className="mt-1 block text-q-caption leading-6 text-q-text-2">
            {lower
              ? "ينزل فوراً عبر المجالس السابقة، وتُضاف ملحوظة الإعادة إلى محاضرها لتوقيع رئيس كل مجلس ومقرره."
              : "يُغلق الموضوع ويعود لمقدّمه ليعدّله ويقدّمه من جديد."}
            {" "}ثم يقدّمه صاحبه كموضوع جديد مرتبط بهذا.
          </span>
        </Button>
      </div>
      {resolution === "return_to_origin" && (
        <label className="grid gap-2 text-q-ui font-bold text-q-text">
          سبب إعادة الموضوع
          <textarea
            aria-label="سبب إعادة الموضوع"
            value={reason}
            onChange={(event) => setReason(event.target.value)}
            rows={4}
            className="rounded-q-control border border-q-border bg-q-surface p-3 font-sans text-q-ui font-normal"
            placeholder="اكتب السبب الذي سيظهر في القرار والمحضر (10 أحرف على الأقل)"
          />
          <span className="text-q-caption font-normal text-q-text-3">
            {reason.trim().length}/10 أحرف على الأقل
          </span>
        </label>
      )}
    </Dialog>
  );
}
