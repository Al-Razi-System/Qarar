// @vitest-environment jsdom

import { render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

const { requireQararSession, qararRpc, redirect } = vi.hoisted(() => ({
  requireQararSession: vi.fn(),
  qararRpc: vi.fn(),
  redirect: vi.fn((path: string): never => { throw new Error(`REDIRECT:${path}`); }),
}));

vi.mock("next/navigation", () => ({ redirect }));
vi.mock("next/image", () => ({ default: () => <div data-testid="cover" /> }));
vi.mock("@/shared/api/qarar-server", () => ({ requireQararSession, qararRpc }));
vi.mock("@/features/authentication/ui/login-form", () => ({
  LoginForm: () => <div>نموذج تسجيل الدخول</div>,
}));
vi.mock("@/shared/ui/logo", () => ({ FullLogo: () => <div>قرار</div> }));

import LoginPage from "./page";

describe("LoginPage session validation", () => {
  beforeEach(() => {
    requireQararSession.mockReset();
    qararRpc.mockReset();
    redirect.mockClear();
  });

  it("shows the login form when a token has no active access context", async () => {
    requireQararSession.mockResolvedValue(undefined);
    qararRpc.mockResolvedValue(null);

    render(await LoginPage());

    expect(screen.getByText("نموذج تسجيل الدخول")).toBeInTheDocument();
    expect(redirect).not.toHaveBeenCalled();
  });

  it("redirects a session with a valid access context to admin", async () => {
    requireQararSession.mockResolvedValue(undefined);
    qararRpc.mockResolvedValue({ user_id: "user-1" });

    await expect(LoginPage()).rejects.toThrow("REDIRECT:/admin");
    expect(redirect).toHaveBeenCalledWith("/admin");
  });

  it("preserves the MFA redirect", async () => {
    requireQararSession.mockRejectedValue(new Error("MFA_REQUIRED"));

    await expect(LoginPage()).rejects.toThrow("REDIRECT:/mfa");
    expect(redirect).toHaveBeenCalledWith("/mfa");
    expect(qararRpc).not.toHaveBeenCalled();
  });
});
