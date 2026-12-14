import { fireEvent, render, screen, within } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { AppShell, type AppAccessContext } from "./app-shell";
vi.mock("@/shared/ui/self-avatar", () => ({ SelfAvatar: () => <span>الصورة</span> }));

const replace = vi.fn();

vi.mock("next/navigation", () => ({
  usePathname: () => "/admin",
  useRouter: () => ({ replace, refresh: vi.fn() }),
}));

const baseAccess: AppAccessContext = {
  user_id: "00000000-0000-0000-0000-000000000001",
  full_name_ar: "مستخدم الاختبار",
  permissions: [],
  roles: [],
};

describe("AppShell governance navigation", () => {
  beforeEach(() => replace.mockClear());

  it("shows the governance model entry to an authorized manager", () => {
    render(<AppShell access={{ ...baseAccess, permissions: ["governance.regulations.manage"] }}><div>المحتوى</div></AppShell>);

    const entries = screen.getAllByRole("link", { name: /تصنيفات الموضوعات/ });
    expect(entries).toHaveLength(2);
    entries.forEach(entry => expect(entry).toHaveAttribute("href", "/admin/governance-model"));
  });

  it("does not expose the governance model entry to an unauthorized user", () => {
    render(<AppShell access={baseAccess}><div>المحتوى</div></AppShell>);

    expect(screen.queryByRole("link", { name: /تصنيفات الموضوعات/ })).not.toBeInTheDocument();
  });

  it("shows WhatsApp administration only to the system administrator", () => {
    const { rerender } = render(<AppShell access={baseAccess}><div>المحتوى</div></AppShell>);
    expect(screen.queryByRole("link", { name: /إشعارات واتساب/ })).not.toBeInTheDocument();
    rerender(<AppShell access={{ ...baseAccess, is_system_admin: true }}><div>المحتوى</div></AppShell>);
    const entries = screen.getAllByRole("link", { name: /إشعارات واتساب/ });
    expect(entries).toHaveLength(2);
    entries.forEach(entry => expect(entry).toHaveAttribute("href", "/admin/settings/notifications"));
  });
});

const menu = () => within(document.querySelector("header") as HTMLElement);

describe("AppShell header menus", () => {
  beforeEach(() => {
    vi.spyOn(globalThis, "fetch").mockImplementation(async () => Response.json({ data: { items: [], unread_count: 0 } }));
  });

  it("closes the account menu on a click elsewhere and on Escape, but not on a click inside it", () => {
    render(<AppShell access={baseAccess}><div>المحتوى</div></AppShell>);
    fireEvent.click(screen.getByRole("button", { name: /قائمة الحساب/ }));
    expect(menu().getByRole("button", { name: "تسجيل الخروج" })).toBeInTheDocument();
    fireEvent.pointerDown(menu().getByRole("button", { name: "تسجيل الخروج" }));
    expect(menu().getByRole("button", { name: "تسجيل الخروج" })).toBeInTheDocument();
    fireEvent.pointerDown(screen.getByText("المحتوى"));
    expect(menu().queryByRole("button", { name: "تسجيل الخروج" })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: /قائمة الحساب/ }));
    fireEvent.keyDown(document, { key: "Escape" });
    expect(menu().queryByRole("button", { name: "تسجيل الخروج" })).not.toBeInTheDocument();
  });

  it("closes the notifications on a click elsewhere", async () => {
    render(<AppShell access={baseAccess}><div>المحتوى</div></AppShell>);
    fireEvent.click(screen.getByRole("button", { name: /^الإشعارات/ }));
    expect(await screen.findByRole("dialog", { name: "الإشعارات" })).toBeInTheDocument();
    fireEvent.pointerDown(screen.getByText("المحتوى"));
    expect(screen.queryByRole("dialog", { name: "الإشعارات" })).not.toBeInTheDocument();
  });

  it("hides the closed mobile drawer outright instead of only sliding it off-screen", () => {
    const { container } = render(<AppShell access={baseAccess}><div>المحتوى</div></AppShell>);
    const drawer = container.querySelector("aside") as HTMLElement;
    expect(drawer.className).toMatch(/\binvisible\b/);
    fireEvent.click(screen.getByRole("button", { name: "فتح القائمة" }));
    expect(drawer.className).not.toMatch(/\binvisible\b/);
    fireEvent.click(within(drawer).getByRole("button", { name: "إغلاق القائمة" }));
    expect(drawer.className).toMatch(/\binvisible\b/);
    fireEvent.click(screen.getByRole("button", { name: "فتح القائمة" }));
    fireEvent.keyDown(document, { key: "Escape" });
    expect(drawer.className).toMatch(/\binvisible\b/);
  });

  it("keeps the header above the live room's own sticky bars", () => {
    const { container } = render(<AppShell access={baseAccess}><div>المحتوى</div></AppShell>);
    expect(container.querySelector("header")?.className).toMatch(/\bz-40\b/);
  });
});
