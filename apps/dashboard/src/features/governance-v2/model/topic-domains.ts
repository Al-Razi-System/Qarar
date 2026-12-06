export type TopicDomain = {
  id: string;
  reference_number: string;
  code: string;
  name_ar: string;
  sort_order: number;
  is_system: boolean;
  system_key: string | null;
  is_active: boolean;
  type_count: number;
};

const ordinals = ["أولاً", "ثانياً", "ثالثاً", "رابعاً", "خامساً", "سادساً", "سابعاً", "ثامناً", "تاسعاً", "عاشراً"];

/** «أولاً»، «ثانياً»… as the minutes write them; beyond ten, the plain number. */
export function domainOrdinal(position: number): string {
  return ordinals[position - 1] ?? `${position}.`;
}

/** The domains a person can pick for a topic type, in the university order. A stopped one stays pickable only if already chosen. */
export function selectableDomains(domains: TopicDomain[], currentCode?: string): TopicDomain[] {
  return [...domains].filter((domain) => domain.is_active || domain.code === currentCode).sort((a, b) => a.sort_order - b.sort_order);
}

/** The ids of the movable domains after moving one of them a step, or null when the move leaves it where it is. */
export function movedOrder(domains: TopicDomain[], id: string, direction: -1 | 1): string[] | null {
  const movable = [...domains].filter((domain) => !domain.is_system).sort((a, b) => a.sort_order - b.sort_order).map((domain) => domain.id);
  const from = movable.indexOf(id);
  const to = from + direction;
  if (from < 0 || to < 0 || to >= movable.length) return null;
  [movable[from], movable[to]] = [movable[to], movable[from]];
  return movable;
}

/** Why a domain cannot be deleted or stopped, in words, or null when it can. */
export function domainLock(domain: TopicDomain): string | null {
  if (domain.is_system) return "مجال نظامي ثابت.";
  if (domain.type_count > 0) return `عليه ${domain.type_count} من التصنيفات؛ انقلها إلى مجال آخر أولاً.`;
  return null;
}
