"use client";

import { useEffect, useEffectEvent, useState } from "react";
import { AlertCircle, ExternalLink, LoaderCircle, RefreshCw } from "lucide-react";
import { Button } from "@/shared/ui/button";

type State = { phase: "loading" } | { phase: "ready"; url: string; saved: boolean } | { phase: "error"; text: string };

/** Saves, then asks the server for the draft printed through the official renderer. */
async function loadPreview(meetingId: string, query: string, prepare: () => Promise<boolean>): Promise<State> {
  try {
    const saved = await prepare();
    const response = await fetch(`/api/admin/meetings/${encodeURIComponent(meetingId)}/minutes/pdf?${query}`, { cache: "no-store" });
    if (!response.ok) {
      const payload = await response.json().catch(() => null) as { error?: { message?: string } } | null;
      throw new Error(payload?.error?.message ?? "تعذر إعداد معاينة المحضر. أعد المحاولة.");
    }
    return { phase: "ready", url: URL.createObjectURL(await response.blob()), saved };
  } catch (reason) {
    return { phase: "error", text: reason instanceof Error ? reason.message : "تعذر إعداد معاينة المحضر. أعد المحاولة." };
  }
}

/**
 * The minutes exactly as the official file will print them: the saved draft goes through the same
 * PDF renderer and letterhead as the approved minutes, so nothing here is an imitation of the layout.
 */
export function MinutesPdfPreview({ meetingId, prepare, query = "draft=1" }: {
  meetingId: string;
  /** Which unsigned text to print: the draft (default) or an amendment, as `amendment=<id>`. */
  query?: string;
  /** Saves what is on screen first; answers whether the server now holds that text. */
  prepare: () => Promise<boolean>;
}) {
  const [state, setState] = useState<State>({ phase: "loading" });
  const [attempt, setAttempt] = useState(0);
  const prepareLatest = useEffectEvent(() => prepare());
  useEffect(() => {
    let alive = true; let created: string | null = null;
    loadPreview(meetingId, query, prepareLatest).then((next) => {
      if (next.phase === "ready") { if (alive) created = next.url; else { URL.revokeObjectURL(next.url); return; } }
      if (alive) setState(next);
    });
    return () => { alive = false; if (created) URL.revokeObjectURL(created); };
  }, [meetingId, query, attempt]);
  const reload = () => { setState({ phase: "loading" }); setAttempt((value) => value + 1); };

  if (state.phase === "loading") return <p role="status" className="flex min-h-64 items-center justify-center gap-2 text-q-caption font-bold text-q-text-2"><LoaderCircle size={18} className="animate-spin text-q-primary" aria-hidden="true" />جارٍ إعداد المحضر بقالبه الرسمي…</p>;
  if (state.phase === "error") return <div role="alert" className="flex min-h-64 flex-col items-center justify-center gap-3 text-q-caption font-bold text-q-danger"><p className="flex items-center gap-2"><AlertCircle size={16} aria-hidden="true" />{state.text}</p><Button variant="secondary" type="button" onClick={reload}><RefreshCw size={15} />إعادة المحاولة</Button></div>;
  return <div className="flex flex-col gap-2">
    <div className="flex flex-wrap items-center justify-between gap-2 text-q-caption text-q-text-2">
      <p>{state.saved ? "هذا هو الملف كما سيُطبع، بقالب الجامعة نفسه. التوقيعات تُضاف بعد المصادقة." : "تعذر حفظ آخر التعديلات؛ المعاينة تعرض آخر نسخة محفوظة."}</p>
      <div className="flex flex-wrap gap-2">
        <Button variant="secondary" type="button" onClick={reload}><RefreshCw size={15} />تحديث</Button>
        <a href={state.url} target="_blank" rel="noopener" className="inline-flex min-h-10 items-center gap-2 rounded-q-control border border-q-border bg-q-surface px-3 text-q-caption font-bold text-q-primary"><ExternalLink size={15} aria-hidden="true" />فتح في نافذة مستقلة</a>
      </div>
    </div>
    <iframe title="معاينة المحضر بقالبه الرسمي" src={`${state.url}#toolbar=0&navpanes=0&view=FitH`} className="h-[80vh] min-h-96 w-full rounded-q-control border border-q-border bg-q-surface-2" />
  </div>;
}
