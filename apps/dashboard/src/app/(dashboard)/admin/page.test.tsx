// @vitest-environment jsdom

import { render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

const { qararRpcV2, logEvent, redirect } = vi.hoisted(() => ({
  qararRpcV2: vi.fn(),
  logEvent: vi.fn(),
  redirect: vi.fn((path: string): never => { throw new Error(`REDIRECT:${path}`); }),
}));

vi.mock("next/navigation", () => ({ redirect }));
vi.mock("@/shared/api/qarar-server", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/shared/api/qarar-server")>()),
  qararRpcV2,
}));
vi.mock("@/shared/observability/logger", () => ({ logEvent }));
vi.mock("@/features/home/ui/home-dashboard", () => ({
  HomeDashboard: () => <div>بيانات اللوحة</div>,
}));

import { QararApiError } from "@/shared/api/qarar-server";
import AdminDashboardPage from "./page";

describe("AdminDashboardPage authentication failures", () => {
  beforeEach(() => {
    qararRpcV2.mockReset();
    logEvent.mockReset();
    redirect.mockClear();
  });

  it.each([
    new Error("UNAUTHENTICATED"),
    new QararApiError("authentication required", 403, "42501"),
  ])("redirects an expired or changed session without logging a server error", async (error) => {
    qararRpcV2.mockRejectedValueOnce(error);

    await expect(AdminDashboardPage()).rejects.toThrow("REDIRECT:/login?next=/admin");

    expect(redirect).toHaveBeenCalledWith("/login?next=/admin");
    expect(logEvent).not.toHaveBeenCalled();
  });

  it("keeps real server failures visible and traceable", async () => {
    qararRpcV2.mockRejectedValueOnce(new QararApiError("database unavailable", 503, "08006"));

    render(await AdminDashboardPage());

    expect(screen.getByText("تعذر تحميل لوحة التحكم الآن.")).toBeInTheDocument();
    expect(logEvent).toHaveBeenCalledWith("error", "home.load_failed", {
      cause: "database unavailable",
    });
  });
});
