import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { TopicDomainsPanel } from "./topic-domains-panel";
import type { TopicDomain } from "../model/topic-domains";

const make = (id: string, sort_order: number, name_ar: string, extra: Partial<TopicDomain> = {}): TopicDomain => ({
  id, reference_number: `TCL-2026-00000${sort_order}`, code: id, name_ar, sort_order, is_system: false, system_key: null, is_active: true, type_count: 0, ...extra,
});
const initial = [
  make("opening", 1, "الافتتاح", { is_system: true, system_key: "opening" }),
  make("admin", 2, "الشؤون الإدارية والمالية"),
  make("academic", 3, "الشؤون الأكاديمية والتعليمية", { type_count: 2 }),
  make("emerging", 4, "ما يستجد من أعمال", { is_system: true, system_key: "emerging" }),
];

type Call = { contract: string; params: Record<string, unknown> };
function mockServer(handler: (call: Call) => unknown) {
  const calls: Call[] = [];
  vi.stubGlobal("fetch", vi.fn(async (_url: string, init: RequestInit) => {
    const call = JSON.parse(init.body as string) as Call;
    calls.push(call);
    try { return new Response(JSON.stringify({ data: handler(call) }), { status: 200 }); }
    catch (error) { return new Response(JSON.stringify({ error: { message: (error as Error).message } }), { status: 400 }); }
  }));
  return calls;
}
afterEach(() => { vi.unstubAllGlobals(); vi.clearAllMocks(); });

describe("TopicDomainsPanel", () => {
  it("lists the domains in the university order with their ordinals and says which are fixed", async () => {
    mockServer(() => ({ items: initial }));
    render(<TopicDomainsPanel />);
    expect(await screen.findByText("الشؤون الإدارية والمالية")).toBeTruthy();
    expect(screen.getAllByText(/^(أولاً|ثانياً|ثالثاً|رابعاً)$/).map((node) => node.textContent)).toEqual(["أولاً", "ثانياً", "ثالثاً", "رابعاً"]);
    expect(screen.getAllByText("نظامي")).toHaveLength(2);
    expect(screen.queryByRole("button", { name: /حذف «الافتتاح»/ })).toBeNull();
  });

  it("explains why a domain with types cannot be deleted or stopped", async () => {
    mockServer(() => ({ items: initial }));
    render(<TopicDomainsPanel />);
    await screen.findByText("الشؤون الأكاديمية والتعليمية");
    expect((screen.getByRole("button", { name: "حذف «الشؤون الأكاديمية والتعليمية»" }) as HTMLButtonElement).disabled).toBe(true);
    expect((screen.getByRole("button", { name: "إيقاف «الشؤون الأكاديمية والتعليمية»" }) as HTMLButtonElement).disabled).toBe(true);
    expect(screen.getByText(/عليه 2 من التصنيفات/)).toBeTruthy();
  });

  it("keeps the add button off until the name is long enough, then adds and shows the result", async () => {
    const calls = mockServer(({ contract }) => contract === "save_topic_domain_v2" ? { id: "new" } : { items: initial });
    render(<TopicDomainsPanel />);
    await screen.findByText("الافتتاح");
    const add = screen.getByRole("button", { name: "إضافة مجال" }) as HTMLButtonElement;
    expect(add.disabled).toBe(true);
    fireEvent.change(screen.getByLabelText("اسم مجال جديد"), { target: { value: "الشؤون القانونية" } });
    expect(add.disabled).toBe(false);
    await act(async () => { fireEvent.click(add); });
    await waitFor(() => expect(screen.getByText(/أُضيف المجال/)).toBeTruthy());
    expect(calls.find((call) => call.contract === "save_topic_domain_v2")?.params).toEqual({ p_domain_id: null, p_name_ar: "الشؤون القانونية" });
  });

  it("shows the server's refusal beside the action and keeps what was typed", async () => {
    mockServer(({ contract }) => { if (contract === "save_topic_domain_v2") throw new Error("يوجد مجال بالاسم نفسه."); return { items: initial }; });
    render(<TopicDomainsPanel />);
    await screen.findByText("الافتتاح");
    fireEvent.change(screen.getByLabelText("اسم مجال جديد"), { target: { value: "الجودة والتطوير" } });
    await act(async () => { fireEvent.click(screen.getByRole("button", { name: "إضافة مجال" })); });
    expect(await screen.findByText("يوجد مجال بالاسم نفسه.")).toBeTruthy();
    expect((screen.getByLabelText("اسم مجال جديد") as HTMLInputElement).value).toBe("الجودة والتطوير");
  });

  it("sends the new order when a domain is moved", async () => {
    const calls = mockServer(({ contract }) => contract === "reorder_topic_domains_v2" ? { items: initial } : { items: initial });
    render(<TopicDomainsPanel />);
    await screen.findByText("الافتتاح");
    await act(async () => { fireEvent.click(screen.getByRole("button", { name: "خفض «الشؤون الإدارية والمالية» خطوة" })); });
    await waitFor(() => expect(calls.some((call) => call.contract === "reorder_topic_domains_v2")).toBe(true));
    expect(calls.find((call) => call.contract === "reorder_topic_domains_v2")?.params).toEqual({ p_ordered_ids: ["academic", "admin"] });
  });

  it("asks before deleting and deletes only after the confirmation", async () => {
    const withEmpty = [...initial.slice(0, 2), make("legal", 3, "الشؤون القانونية"), ...initial.slice(2)];
    const calls = mockServer(() => ({ items: withEmpty }));
    render(<TopicDomainsPanel />);
    await screen.findByText("الشؤون القانونية");
    await act(async () => { fireEvent.click(screen.getByRole("button", { name: "حذف «الشؤون القانونية»" })); });
    expect(calls.some((call) => call.contract === "delete_topic_domain_v2")).toBe(false);
    await act(async () => { fireEvent.click(await screen.findByRole("button", { name: "حذف المجال" })); });
    await waitFor(() => expect(calls.some((call) => call.contract === "delete_topic_domain_v2")).toBe(true));
  });

  it("shows a load failure with a retry", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => new Response(JSON.stringify({ error: { message: "لا تملك الصلاحية." } }), { status: 403 })));
    render(<TopicDomainsPanel />);
    expect(await screen.findByText("لا تملك الصلاحية.")).toBeTruthy();
    expect(screen.getByRole("button", { name: "إعادة المحاولة" })).toBeTruthy();
  });
});
