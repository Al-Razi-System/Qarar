"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { meetingRpc } from "@/features/meetings/api/meetings-client";
import { InlineMessage } from "@/shared/ui/inline-message";

type Closure = {
  id: string; closed_at: string; reason: string; meeting_id: string; meeting_no: string | null; meeting_title: string;
  topic_title: string | null; agenda_order: number; result: string; eligible_count: number; self_cast_count: number;
  missing: Array<{ user_id: string; full_name_ar: string; assigned: "none" | "approve" | "reject" | "abstain" }>;
  closed_by_name_ar: string;
};

const ASSIGNED: Record<Closure["missing"][number]["assigned"], string> = { none: "لم يصوّت", approve: "موافق (حدّده الرئيس)", reject: "غير موافق (حدّده الرئيس)", abstain: "ممتنع (حدّده الرئيس)" };
const RESULT: Record<string, string> = { approved: "موافقة", rejected: "عدم موافقة", tied: "تعادل", no_votes: "بلا أصوات" };
const when = new Intl.DateTimeFormat("ar-SA-u-ca-gregory-nu-latn", { day: "numeric", month: "long", year: "numeric", hour: "numeric", minute: "2-digit" });

/** Every vote the council's chair closed before all members voted (owner decision, 21 December 2026). */
export function ChairVoteClosuresPanel({ councilId }: { councilId: string }) {
  const [data, setData] = useState<{ count: number; items: Closure[] } | null>(null);
  const [state, setState] = useState<"loading" | "ready" | "hidden" | "error">("loading");
  useEffect(() => {
    let alive = true;
    meetingRpc<{ count: number; items: Closure[] }>("list_chair_vote_closures_v2", { p_governance_unit_id: councilId })
      .then((value) => { if (alive) { setData(value); setState("ready"); } })
      .catch((error: unknown) => { if (alive) setState(/صلاحية|اختصاص/.test(error instanceof Error ? error.message : "") ? "hidden" : "error"); });
    return () => { alive = false; };
  }, [councilId]);
  if (state === "hidden" || state === "loading") return null;
  return (
    <section aria-label="إغلاق التصويت قبل اكتمال الأصوات" className="mt-6 flex flex-col gap-3">
      <h3 className="m-0 text-q-h3 font-bold text-q-text">إغلاق التصويت قبل اكتمال الأصوات {data ? `(${data.count})` : ""}</h3>
      <p className="m-0 text-q-caption text-q-text-2">التصويتات التي أغلقها رئيس المجلس أو مقرره قبل أن يصوّت جميع الأعضاء، مع سبب كل إغلاق وما سُجّل لمن لم يصوّت.</p>
      {state === "error" && <InlineMessage tone="error">تعذر تحميل سجل إغلاق التصويت.</InlineMessage>}
      {data?.count === 0 && <p className="m-0 text-q-ui text-q-text-2">لم يُغلق أي تصويت بهذه الطريقة.</p>}
      {data?.items.map((item) => (
        <details key={item.id} className="rounded-q-control border border-q-border bg-q-surface">
          <summary className="flex min-h-11 cursor-pointer list-none flex-wrap items-center justify-between gap-2 px-4 py-2 text-q-ui">
            <span className="font-bold text-q-text">البند {item.agenda_order}: {item.topic_title ?? "بند"}</span>
            <span className="text-q-caption text-q-text-2">{when.format(new Date(item.closed_at))} · صوّت {item.self_cast_count} من {item.eligible_count} · {RESULT[item.result] ?? item.result}</span>
          </summary>
          <div className="flex flex-col gap-2 border-t border-q-border p-4 text-q-ui text-q-text">
            <p className="m-0"><span className="font-bold">السبب:</span> {item.reason}</p>
            <p className="m-0"><span className="font-bold">أغلقه:</span> {item.closed_by_name_ar}</p>
            <p className="m-0"><span className="font-bold">الاجتماع:</span> <Link className="text-q-link underline" href={`/admin/meetings/${item.meeting_id}`}>{item.meeting_no ? `${item.meeting_no} · ` : ""}{item.meeting_title}</Link></p>
            <ul className="m-0 grid gap-1 ps-5">{item.missing.map((person) => <li key={person.user_id}>{person.full_name_ar}: {ASSIGNED[person.assigned]}</li>)}</ul>
          </div>
        </details>
      ))}
    </section>
  );
}
