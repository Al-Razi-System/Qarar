import { describe, expect, it } from "vitest";
import { groupAgendaByDomain, type AgendaStructure } from "./agenda-structure";

const structure: AgendaStructure = {
  domains: [
    { id: "d1", name_ar: "الافتتاح", sort_order: 1, system_key: "opening" },
    { id: "d2", name_ar: "الشؤون الإدارية والمالية", sort_order: 2, system_key: "administrative_financial" },
    { id: "d3", name_ar: "الشؤون الأكاديمية والتعليمية", sort_order: 3, system_key: "academic" },
    { id: "d7", name_ar: "ما يستجد من أعمال", sort_order: 7, system_key: "emerging" },
  ],
  items: [
    { agenda_item_id: "a", domain_id: "d2", domain_sort: 2 },
    { agenda_item_id: "b", domain_id: null, domain_sort: 7 },
    { agenda_item_id: "c", domain_id: "d2", domain_sort: 2 },
  ],
  opening_items: [
    { key: "previous_minutes_approval", order: 2, status: "pending", title_ar: "قراءة وإقرار محضر الاجتماع السابق" },
    { key: "agenda_approval", order: 1, status: "done", title_ar: "قراءة وإقرار جدول الأعمال" },
  ],
  can_complete_opening: false,
};
const items = [{ id: "a" }, { id: "b" }, { id: "c" }];

describe("agenda sections", () => {
  it("opens with the procedural items, then follows the domain order and numbers the shown sections", () => {
    const sections = groupAgendaByDomain(items, structure);
    expect(sections.map((section) => `${section.ordinal} ${section.title}`)).toEqual(["أولاً الافتتاح", "ثانياً الشؤون الإدارية والمالية", "ثالثاً ما يستجد من أعمال"]);
    expect(sections[0].opening.map((item) => item.key)).toEqual(["agenda_approval", "previous_minutes_approval"]);
  });
  it("keeps the order of the topics inside a domain and puts an untyped topic under the emerging domain", () => {
    const sections = groupAgendaByDomain(items, structure);
    expect(sections[1].items.map((item) => item.id)).toEqual(["a", "c"]);
    expect(sections[2].items.map((item) => item.id)).toEqual(["b"]);
  });
  it("skips a domain with nothing in it", () => {
    expect(groupAgendaByDomain(items, structure).some((section) => section.title === "الشؤون الأكاديمية والتعليمية")).toBe(false);
  });
  it("stays one flat section until the structure arrives", () => {
    const sections = groupAgendaByDomain(items, null);
    expect(sections).toHaveLength(1);
    expect(sections[0].items).toHaveLength(3);
  });
  it("never drops a topic whose domain is unknown", () => {
    const sections = groupAgendaByDomain([...items, { id: "z" }], { ...structure, items: [...structure.items, { agenda_item_id: "z", domain_id: "gone", domain_sort: 9 }] });
    expect(sections.at(-1)?.items.map((item) => item.id)).toEqual(["z"]);
  });
});
