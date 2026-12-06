import { describe, expect, it } from "vitest";
import { domainLock, domainOrdinal, movedOrder, selectableDomains, type TopicDomain } from "./topic-domains";

const make = (id: string, sort_order: number, extra: Partial<TopicDomain> = {}): TopicDomain => ({
  id, reference_number: `TCL-2026-00000${sort_order}`, code: id, name_ar: id, sort_order, is_system: false, system_key: null, is_active: true, type_count: 0, ...extra,
});
const list = [make("opening", 1, { is_system: true }), make("a", 2), make("b", 3), make("c", 4), make("emerging", 5, { is_system: true })];

describe("topic domains", () => {
  it("writes the ordinal the way the minutes do", () => {
    expect([1, 2, 7, 10].map(domainOrdinal)).toEqual(["أولاً", "ثانياً", "سابعاً", "عاشراً"]);
    expect(domainOrdinal(11)).toBe("11.");
  });
  it("moves a domain one step among the movable ones only", () => {
    expect(movedOrder(list, "b", -1)).toEqual(["b", "a", "c"]);
    expect(movedOrder(list, "b", 1)).toEqual(["a", "c", "b"]);
  });
  it("does not move the first up, the last down, or a system domain", () => {
    expect(movedOrder(list, "a", -1)).toBeNull();
    expect(movedOrder(list, "c", 1)).toBeNull();
    expect(movedOrder(list, "opening", 1)).toBeNull();
  });
  it("offers active domains in order, plus a stopped one the type already uses", () => {
    const withStopped = [...list, make("old", 9, { is_active: false })];
    expect(selectableDomains(withStopped).map((domain) => domain.id)).toEqual(["opening", "a", "b", "c", "emerging"]);
    expect(selectableDomains(withStopped, "old").map((domain) => domain.id)).toContain("old");
  });
  it("says why a domain is locked", () => {
    expect(domainLock(list[0])).toBe("مجال نظامي ثابت.");
    expect(domainLock(make("x", 2, { type_count: 3 }))).toContain("3");
    expect(domainLock(make("x", 2))).toBeNull();
  });
});
