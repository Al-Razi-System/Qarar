"use client";

import { CheckCircle2, Circle } from "lucide-react";
import { Badge } from "@/shared/ui/badge";
import { Button } from "@/shared/ui/button";
import { InlineMessage } from "@/shared/ui/inline-message";
import type { OpeningItem } from "../model/agenda-structure";

type Props = {
  items: OpeningItem[];
  /** Present only for the chair and the rapporteur of a meeting in progress. */
  onComplete?: (key: OpeningItem["key"]) => void;
  pendingKey?: string | null;
  error?: string | null;
};

/** The procedural items every meeting opens with: approved by the council, never voted on as a topic. */
export function OpeningItemsList({ items, onComplete, pendingKey = null, error = null }: Props) {
  return <div className="grid gap-2">
    <ul className="m-0 grid list-none gap-2 p-0">
      {items.map((item, index) => {
        const done = item.status === "done";
        return <li key={item.key} className="flex flex-wrap items-center gap-3 rounded-q-card border border-q-border bg-q-surface p-3">
          {done ? <CheckCircle2 size={20} className="text-q-success" aria-hidden="true" /> : <Circle size={20} className="text-q-text-3" aria-hidden="true" />}
          <span className="min-w-0 grow basis-60 text-q-body font-semibold text-q-text">{index + 1}. {item.title_ar}</span>
          {done
            ? <Badge tone="success">{item.completed_by_name_ar ? `أُقرّ بواسطة ${item.completed_by_name_ar}` : "أُقرّ"}</Badge>
            : onComplete
              ? <Button variant="secondary" pending={pendingKey === item.key} pendingLabel="جارٍ التسجيل…" disabled={pendingKey !== null} onClick={() => onComplete(item.key)}>تسجيل الإقرار</Button>
              : <Badge tone="neutral">بانتظار الإقرار</Badge>}
        </li>;
      })}
    </ul>
    {error && <InlineMessage tone="error">{error}</InlineMessage>}
  </div>;
}
