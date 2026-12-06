import { domainOrdinal } from "@/features/governance-v2/model/topic-domains";

export type OpeningItem = {
  key: "agenda_approval" | "previous_minutes_approval" | "previous_decisions_follow_up";
  order: number;
  /** pending → in_discussion (opened, shown to the council) → done (confirmed with a recorded resolution). */
  status: "pending" | "in_discussion" | "done";
  title_ar: string;
  completed_at?: string | null;
  completed_by_name_ar?: string | null;
  opened_at?: string | null;
  resolution_text?: string | null;
  resolution_edited?: boolean;
};
export type AgendaStructure = {
  domains: Array<{ id: string; name_ar: string; sort_order: number; system_key: string | null }>;
  items: Array<{ agenda_item_id: string; domain_id: string | null; domain_sort: number }>;
  opening_items: OpeningItem[];
  can_complete_opening: boolean;
};
export type AgendaSection<T> = { key: string; ordinal: string; title: string; opening: OpeningItem[]; items: T[] };

/**
 * The agenda as the minutes lay it out: one section per domain in the university order, the opening
 * section first with its procedural items, and a topic with no typed domain in «ما يستجد من أعمال».
 * Without a structure the agenda stays one flat section.
 */
export function groupAgendaByDomain<T extends { id: string }>(items: T[], structure: AgendaStructure | null | undefined): AgendaSection<T>[] {
  if (!structure) return [{ key: "flat", ordinal: "", title: "", opening: [], items }];
  const domains = [...structure.domains].sort((a, b) => a.sort_order - b.sort_order);
  const emerging = domains.find((domain) => domain.system_key === "emerging");
  const domainOf = new Map(structure.items.map((entry) => [entry.agenda_item_id, entry.domain_id ?? emerging?.id ?? null]));
  const opening = [...structure.opening_items].sort((a, b) => a.order - b.order);
  const sections: Array<Omit<AgendaSection<T>, "ordinal">> = [];
  for (const domain of domains) {
    const own = items.filter((item) => domainOf.get(item.id) === domain.id);
    const isOpening = domain.system_key === "opening";
    if (own.length === 0 && !(isOpening && opening.length > 0)) continue;
    sections.push({ key: domain.id, title: domain.name_ar, opening: isOpening ? opening : [], items: own });
  }
  // A topic whose domain was removed from the list still has to appear.
  const placed = new Set(sections.flatMap((section) => section.items.map((item) => item.id)));
  const stray = items.filter((item) => !placed.has(item.id));
  if (stray.length) sections.push({ key: "stray", title: "مواضيع أخرى", opening: [], items: stray });
  return sections.map((section, index) => ({ ...section, ordinal: domainOrdinal(index + 1) }));
}


export type OpeningPreviousMeeting = { meeting_id: string; meeting_no: string; title_ar: string; scheduled_date: string };
export type OpeningMinutes = { text: string; approved_at: string | null };
export type OpeningDocument = { id: string; file_name: string; mime_type: string; file_size_bytes: number; created_at: string };
export type OpeningTask = {
  id: string; action_no: string; title_ar: string;
  status: "new" | "in_progress" | "submitted" | "completed" | "overdue" | "closed";
  progress_percent: number; due_date: string | null; overdue: boolean; assignee_ar: string | null;
};
export type OpeningDecision = { decision_id: string; decision_no: string; decision_text: string; agenda_title_ar: string | null; tasks: OpeningTask[] };
export type OpeningAgendaEntry = { agenda_item_id: string; agenda_order: number; title_ar: string; topic_no: string | null; domain_id: string | null; domain_name_ar: string | null };

/** What the server shows the council for one opening item. Only the fields of that item's kind are present. */
export type OpeningItemView = {
  item: Pick<OpeningItem, "key" | "order" | "status" | "opened_at" | "completed_at" | "resolution_text" | "resolution_edited" | "completed_by_name_ar">;
  default_resolution_text: string;
  can_run: boolean;
  agenda?: OpeningAgendaEntry[];
  previous_meeting?: OpeningPreviousMeeting | null;
  minutes?: OpeningMinutes | null;
  document?: OpeningDocument | null;
  can_upload?: boolean;
  decisions?: OpeningDecision[];
  summary?: { total: number; completed: number; overdue: number; not_started: number; average_progress: number } | null;
  fallback_minutes?: OpeningMinutes | null;
};

/**
 * The room is in its opening while an opening item is unconfirmed and no agenda item has begun. A meeting whose
 * topics already started before this flow existed is never sent back to the opening.
 */
export function isOpeningPhase(structure: AgendaStructure | null | undefined, agenda: Array<{ agenda_status?: string | null }>, hasVotesOrDecisions: boolean) {
  if (!structure || structure.opening_items.length === 0 || hasVotesOrDecisions) return false;
  if (structure.opening_items.every((item) => item.status === "done")) return false;
  return agenda.every((item) => (item.agenda_status ?? "pending") === "pending");
}

/** The item on screen: the one under discussion, else the first not yet opened. */
export function currentOpeningItem(items: OpeningItem[]): OpeningItem | null {
  const ordered = [...items].sort((a, b) => a.order - b.order);
  return ordered.find((item) => item.status === "in_discussion") ?? ordered.find((item) => item.status === "pending") ?? null;
}
