import { act, cleanup, render, screen, waitFor } from "@testing-library/react";
import { StrictMode } from "react";
import userEvent from "@testing-library/user-event";
import { afterEach, describe, expect, it, vi } from "vitest";

vi.mock("./managed-user-avatar-dialog", () => ({
  ManagedUserAvatarEditor: ({ user }: { user: ManagedUser }) => <section aria-label="الصورة الشخصية">{user.full_name_ar}</section>,
}));
import { UsersTable, type ManagedUser } from "./users-table";

const firstPage: ManagedUser[] = Array.from({ length: 25 }, (_, index) => ({
  id: `00000000-0000-4000-8000-${String(index + 1).padStart(12, "0")}`,
  email: `user${index + 1}@example.test`,
  full_name_ar: `مستخدم ${index + 1}`,
  employee_no: String(index + 1),
  job_title: null,
  status: "active",
  is_system_admin: false,
  roles: [],
}));

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
});

describe("UsersTable", () => {
  it("لا يعيد تحميل الصفحة الأولى بسبب التشغيل المزدوج لتأثيرات React", async () => {
    vi.useFakeTimers();
    const fetchMock = vi.spyOn(globalThis, "fetch");

    render(<StrictMode><UsersTable users={firstPage} total={26} /></StrictMode>);
    await act(async () => { await vi.advanceTimersByTimeAsync(400); });

    expect(fetchMock).not.toHaveBeenCalled();
    vi.useRealTimers();
  });

  it("يجلب الصفحة التالية من الخادم ولا يحصر العرض في أول 25 مستخدماً", async () => {
    const user = userEvent.setup();
    const fetchMock = vi.spyOn(globalThis, "fetch").mockResolvedValue(
      new Response(JSON.stringify({
        items: [{ ...firstPage[0], id: "00000000-0000-4000-8000-000000000026", email: "user26@example.test", full_name_ar: "مستخدم 26" }],
        total: 26,
      }), { status: 200 }),
    );

    render(<UsersTable users={firstPage} total={26} />);
    await user.click(screen.getByRole("button", { name: "الصفحة التالية" }));

    await waitFor(() => expect(fetchMock).toHaveBeenCalledOnce());
    expect(String(fetchMock.mock.calls[0]?.[0])).toContain("offset=25");
    expect(await screen.findByText("مستخدم 26")).toBeVisible();
  });

  it("ينفذ البحث على الخادم ويعرض سبب الفشل في مكان الجدول", async () => {
    const user = userEvent.setup();
    vi.useFakeTimers({ shouldAdvanceTime: true });
    vi.spyOn(globalThis, "fetch").mockResolvedValue(
      new Response(JSON.stringify({ message: "تعذر تحميل المستخدمين حالياً." }), { status: 500 }),
    );

    render(<UsersTable users={firstPage} total={26} />);
    await user.type(screen.getByPlaceholderText("ابحث بالاسم، البريد أو الرقم الوظيفي..."), "طارق");
    await vi.advanceTimersByTimeAsync(400);

    expect(await screen.findByText("تعذر تحميل المستخدمين حالياً.")).toBeVisible();
    vi.useRealTimers();
  });
  it("يعرض تعيين كلمة مرور مؤقتة لمدير النظام فقط ولا يعرضه على حسابه", async () => {
    const actor = userEvent.setup();
    const { rerender } = render(<UsersTable users={firstPage.slice(0, 2)} total={2} />);
    await actor.click(screen.getByRole("button", { name: "عمليات مستخدم 1" }));
    expect(screen.queryByRole("button", { name: "تعيين كلمة مرور مؤقتة" })).not.toBeInTheDocument();
    await actor.click(screen.getByRole("button", { name: "إغلاق قائمة العمليات" }));
    rerender(<UsersTable users={firstPage.slice(0, 2)} total={2} canSetTemporaryPassword currentUserId={firstPage[1].id} />);
    await actor.click(screen.getByRole("button", { name: "عمليات مستخدم 2" }));
    expect(screen.queryByRole("button", { name: "تعيين كلمة مرور مؤقتة" })).not.toBeInTheDocument();
    await actor.click(screen.getByRole("button", { name: "إغلاق قائمة العمليات" }));
    await actor.click(screen.getByRole("button", { name: "عمليات مستخدم 1" }));
    await actor.click(screen.getByRole("button", { name: "تعيين كلمة مرور مؤقتة" }));
    expect(screen.getByRole("dialog", { name: "تعيين كلمة مرور مؤقتة" })).toBeVisible();
  });
  it("يشرح أن الحساب المقفل يحتاج فك القفل قبل تعيين كلمة مؤقتة", async () => {
    const actor = userEvent.setup();
    render(<UsersTable users={[{ ...firstPage[0], status: "suspended" }]} total={1} canSetTemporaryPassword />);
    await actor.click(screen.getByRole("button", { name: "عمليات مستخدم 1" }));
    expect(screen.queryByRole("button", { name: "تعيين كلمة مرور مؤقتة" })).not.toBeInTheDocument();
    expect(screen.getByText("تعيين كلمة مرور مؤقتة يتطلب حسابًا نشطًا؛ فك القفل أولًا.")).toBeVisible();
  });
  it("يجعل قائمة العمليات الطويلة قابلة للتمرير داخل مساحة الشاشة", async () => {
    const actor = userEvent.setup();
    render(<UsersTable users={firstPage.slice(0, 1)} total={1} canManageSubmissionScopes canSetTemporaryPassword />);
    await actor.click(screen.getByRole("button", { name: "عمليات مستخدم 1" }));
    const menu = screen.getByRole("menu", { name: "إجراءات الحساب" });
    expect(menu).toHaveClass("overflow-y-auto");
    expect(menu.style.maxHeight).toContain("100dvh");
  });
  it("يبقي قائمة إجراءات الحساب مفتوحة عند التمرير داخلها، ويغلقها عند تمرير الصفحة", async () => {
    const actor = userEvent.setup();
    render(<UsersTable users={firstPage.slice(0, 1)} total={1} canManageSubmissionScopes canSetTemporaryPassword />);
    await actor.click(screen.getByRole("button", { name: "عمليات مستخدم 1" }));
    const menu = screen.getByRole("menu", { name: "إجراءات الحساب" });
    act(() => { menu.dispatchEvent(new Event("scroll")); });
    expect(screen.getByRole("menu", { name: "إجراءات الحساب" })).toBeInTheDocument();
    act(() => { document.dispatchEvent(new Event("scroll")); });
    expect(screen.queryByRole("menu", { name: "إجراءات الحساب" })).not.toBeInTheDocument();
  });
  it("يعرض إدارة الصورة داخل تعديل بيانات المستخدم للمخول فقط", async () => {
    const actor = userEvent.setup();
    const fetchMock = vi.spyOn(globalThis, "fetch").mockResolvedValue(new Response(JSON.stringify(firstPage[0]), { status: 200 }));
    const { rerender } = render(<UsersTable users={firstPage.slice(0, 1)} total={1} />);
    await actor.click(screen.getByRole("button", { name: "عمليات مستخدم 1" }));
    expect(screen.queryByRole("button", { name: "إدارة الصورة الشخصية" })).not.toBeInTheDocument();
    await actor.click(screen.getByRole("button", { name: "تعديل بيانات المستخدم" }));
    await screen.findByRole("dialog", { name: "تعديل بيانات المستخدم" });
    expect(screen.queryByRole("region", { name: "الصورة الشخصية" })).not.toBeInTheDocument();
    await actor.click(screen.getByRole("button", { name: "إغلاق" }));

    rerender(<UsersTable users={firstPage.slice(0, 1)} total={1} canManageUserAvatars />);
    await actor.click(screen.getByRole("button", { name: "عمليات مستخدم 1" }));
    expect(screen.queryByRole("button", { name: "إدارة الصورة الشخصية" })).not.toBeInTheDocument();
    await actor.click(screen.getByRole("button", { name: "تعديل بيانات المستخدم" }));
    expect(await screen.findByRole("region", { name: "الصورة الشخصية" })).toBeVisible();
    expect(fetchMock).toHaveBeenCalled();
  });
});
