import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, describe, expect, it, vi } from "vitest";
import { MemberOrderDialog } from "./member-order-dialog";

const rows = [
  { user_id: "c", full_name_ar: "الرئيس", role_name_ar: "رئيس المجلس", is_leadership: true },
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
afterEach(() => vi.unstubAllGlobals());

describe("MemberOrderDialog", () => {
  it("keeps the leadership first and saves the new order of the members", async () => {
    const fetchMock = mockFetch();
    const user = userEvent.setup();
    render(<MemberOrderDialog councilId="u" onClose={vi.fn()} />);
    await screen.findByText("عضو ثان");
    expect((screen.getByRole("button", { name: "رفع عضو أول" }) as HTMLButtonElement).disabled).toBe(true);
    await user.click(screen.getByRole("button", { name: "رفع عضو ثان" }));
    await user.click(screen.getByRole("button", { name: "حفظ الترتيب" }));
    await waitFor(() => expect(screen.getByText(/حُفظ ترتيب الأعضاء/)).toBeTruthy());
    const saved = JSON.parse(String(fetchMock.mock.calls.at(-1)?.[1]?.body));
    expect(saved).toEqual({ contract: "set_member_display_order_v2", params: { p_unit_id: "u", p_ordered_user_ids: ["c", "b", "a"] } });
  });
  it("shows the server's refusal in place", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => ({ ok: false, json: async () => ({ error: { message: "ترتيب الأعضاء من اختصاص رئيس المجلس ومقرره ومدير المجلس." } }) })));
    render(<MemberOrderDialog councilId="u" onClose={vi.fn()} />);
    expect(await screen.findByText(/من اختصاص رئيس المجلس/)).toBeTruthy();
  });
});
