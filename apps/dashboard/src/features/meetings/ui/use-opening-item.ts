"use client";

import { useEffect, useState } from "react";
import { liveMeetingRpc } from "../api/live-meeting-client";
import type { OpeningItemView } from "../model/agenda-structure";

type State = { key: string; view: OpeningItemView | null; error: string | null };

/**
 * What an opening item shows the council. It is read again when the item's status changes (`version`), so every
 * screen shows the same content as the chair opens and confirms items. A failed read says why and can be retried.
 */
export function useOpeningItem(meetingId: string, itemKey: string | null, version: string, retry: number) {
  const [state, setState] = useState<State | null>(null);
  useEffect(() => {
    if (!itemKey) return;
    const controller = new AbortController();
    liveMeetingRpc<OpeningItemView>("get_meeting_opening_item_v2", { p_meeting_id: meetingId, p_item_key: itemKey }, { signal: controller.signal })
      .then((view) => setState({ key: itemKey, view, error: null }))
      .catch((error: unknown) => {
        if (controller.signal.aborted) return;
        setState({ key: itemKey, view: null, error: error instanceof Error && /[؀-ۿ]/.test(error.message) ? error.message : "تعذر تحميل محتوى البند. أعد المحاولة." });
      });
    return () => controller.abort();
  }, [meetingId, itemKey, version, retry]);
  const current = state && state.key === itemKey ? state : null;
  return { view: current?.view ?? null, error: current?.error ?? null, loading: Boolean(itemKey) && !current };
}
