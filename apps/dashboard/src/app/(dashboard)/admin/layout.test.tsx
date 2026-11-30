// @vitest-environment jsdom

import { render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import AdminLayout from "./layout";

const { requireQararSession, qararRpc, redirect } = vi.hoisted(() => ({
  requireQararSession: vi.fn(),
  qararRpc: vi.fn(),
  redirect: vi.fn((path: string): never => { throw new Error(`REDIRECT:${path}`); }),
}));

vi.mock("next/navigation", () => ({ redirect }));
vi.mock("@/shared/api/qarar-server", () => ({ requireQararSession, qararRpc }));
vi.mock("@/widgets/app-shell/ui/app-shell", () => ({
  AppShell: ({ children, access }: { children: React.ReactNode; access: { full_name_ar?: string } }) => (
    <div data-testid="app-shell" data-name={access.full_name_ar}>{children}</div>
  ),
}));

describe("AdminLayout access context guard", () => {
  beforeEach(() => {
    requireQararSession.mockReset();
    qararRpc.mockReset();
    redirect.mockClear();
  });

  it("redirects to login when the access context is null", async () => {
    qararRpc.mockResolvedValue(null);

    await expect(AdminLayout({ children: <div>المحتوى</div> })).rejects.toThrow("REDIRECT:/login");
    expect(redirect).toHaveBeenCalledWith("/login");
  });

  it("renders the shell when the access context is valid", async () => {
    qararRpc.mockResolvedValue({ user_id: "user-1", full_name_ar: "مستخدم الاختبار" });

    render(await AdminLayout({ children: <div>المحتوى</div> }));

    expect(screen.getByTestId("app-shell")).toHaveAttribute("data-name", "مستخدم الاختبار");
    expect(screen.getByText("المحتوى")).toBeInTheDocument();
  });
});
