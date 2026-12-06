import { domainOrdinal } from "@/features/governance-v2/model/topic-domains";

export type OpeningItem = {
  key: "agenda_approval" | "previous_minutes_approval" | "previous_decisions_follow_up";
  order: number;
  status: "pending" | "done";
  title_ar: string;
  completed_at?: string | null;
  completed_by_name_ar?: string | null;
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
