"use client";

import { useEffect, useState } from "react";
import { liveMeetingRpc } from "../api/live-meeting-client";
import type { AgendaStructure } from "../model/agenda-structure";

/**
 * The domains and opening items the agenda follows. They only decorate the agenda, so a failed read
 * leaves the flat agenda in place. `version` re-reads it after the agenda changes.
 */
export function useAgendaStructure(meetingId: string | null | undefined, version: string | number | null | undefined): AgendaStructure | null {
  const [state, setState] = useState<{ meetingId: string; structure: AgendaStructure } | null>(null);
  useEffect(() => {
    if (!meetingId) return;
    const controller = new AbortController();
    liveMeetingRpc<AgendaStructure>("get_meeting_agenda_structure_v2", { p_meeting_id: meetingId }, { signal: controller.signal })
      .then((structure) => setState({ meetingId, structure }))
      .catch(() => undefined);
    return () => controller.abort();
  }, [meetingId, version]);
  return state && state.meetingId === meetingId ? state.structure : null;
}
