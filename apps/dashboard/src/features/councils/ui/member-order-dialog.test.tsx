import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, describe, expect, it, vi } from "vitest";
import { MemberOrderDialog } from "./member-order-dialog";

const rows = [
  { user_id: "c", full_name_ar: "الرئيس", role_name_ar: "رئيس المجلس", is_leadership: true },
  { user_id: "r", full_name_ar: "المقرر", role_name_ar: "مقرر المجلس", is_leadership: false },
  { user_id: "a", full_name_ar: "عضو أول", role_name_ar: "عضو", is_leadership: false },
  { user_id: "b", full_name_ar: "عضو ثان", role_name_ar: "عضو", is_leadership: false },
];
function mockFetch() {
  const fetchMock = vi.fn(async (_url: string, init?: RequestInit) => {
    const { contract } = JSON.parse(String(init?.body));
    return { ok: true, json: async () => ({ data: contract === "get_member_display_order_v2" ? rows : { ok: true } }) };
  });
  vi.stubGlobal("fetch", fetchMock);
  return fetchMock;
}
const lastSaved = (fetchMock: ReturnType<typeof mockFetch>) => JSON.parse(String(fetchMock.mock.calls.at(-1)?.[1]?.body));
afterEach(() => vi.unstubAllGlobals());

describe("MemberOrderDialog", () => {
  it("gives the chair no handle and every other member, the rapporteur included, a drag handle", async () => {
    mockFetch();
    render(<MemberOrderDialog councilId="u" onClose={vi.fn()} />);
    await screen.findByText("عضو ثان");
    expect(screen.queryByRole("button", { name: /^نقل الرئيس/ })).toBeNull();
    expect(screen.getByRole("button", { name: /^نقل المقرر/ })).toBeTruthy();
    expect(screen.getByText("ثابت في الصدارة")).toBeTruthy();
  });
  it("drags a member by its handle to where the pointer is released, never above the chair", async () => {
    const fetchMock = mockFetch();
    render(<MemberOrderDialog councilId="u" onClose={vi.fn()} />);
    await screen.findByText("عضو ثان");
    // Each row is 50px tall, top to bottom in list order.
    for (const [index, name] of ["الرئيس", "المقرر", "عضو أول", "عضو ثان"].entries()) {
      const item = screen.getByText(name).closest("li") as HTMLLIElement;
      item.getBoundingClientRect = () => ({ top: index * 50, height: 50, bottom: index * 50 + 50, left: 0, right: 0, width: 0, x: 0, y: index * 50, toJSON: () => ({}) });
    }
    const handle = screen.getByRole("button", { name: /^نقل عضو ثان/ });
    fireEvent.pointerDown(handle, { pointerId: 1, clientY: 175 });
    fireEvent.pointerMove(handle, { pointerId: 1, clientY: 5 });
    fireEvent.pointerUp(handle, { pointerId: 1, clientY: 5 });
    await userEvent.setup().click(screen.getByRole("button", { name: "حفظ الترتيب" }));
    await waitFor(() => expect(screen.getByText(/حُفظ ترتيب الأعضاء/)).toBeTruthy());
    expect(lastSaved(fetchMock)).toEqual({ contract: "set_member_display_order_v2", params: { p_unit_id: "u", p_ordered_user_ids: ["c", "b", "r", "a"] } });
  });
  it("moves a member with the arrow keys on its handle and announces the new place", async () => {
    const fetchMock = mockFetch();
    const user = userEvent.setup();
    render(<MemberOrderDialog councilId="u" onClose={vi.fn()} />);
    await screen.findByText("عضو ثان");
    screen.getByRole("button", { name: /^نقل المقرر/ }).focus();
    await user.keyboard("{ArrowDown}");
    expect(screen.getByText("المقرر في الموضع 3")).toBeTruthy();
    await user.click(screen.getByRole("button", { name: "حفظ الترتيب" }));
    await waitFor(() => expect(lastSaved(fetchMock).params.p_ordered_user_ids).toEqual(["c", "a", "r", "b"]));
  });
  it("shows the server's refusal in place", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => ({ ok: false, json: async () => ({ error: { message: "ترتيب الأعضاء من اختصاص رئيس المجلس ومقرره ومدير المجلس." } }) })));
    render(<MemberOrderDialog councilId="u" onClose={vi.fn()} />);
    expect(await screen.findByText(/من اختصاص رئيس المجلس/)).toBeTruthy();
  });
});
