// @vitest-environment jsdom
import { cleanup, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, describe, expect, it, vi } from "vitest";
import { TemporaryPasswordDialog, temporaryPasswordProblem } from "./temporary-password-dialog";

const user = { id: "u1", full_name_ar: "أ. صالح باحاج" };
afterEach(() => { cleanup(); vi.unstubAllGlobals(); });

describe("TemporaryPasswordDialog", () => {
  it("يطبق سياسة كلمة المرور نفسها التي يفرضها الخادم", () => {
    expect(temporaryPasswordProblem("short")).not.toBeNull();
    expect(temporaryPasswordProblem("alllowercase1!x")).not.toBeNull();
    expect(temporaryPasswordProblem("NoDigitsHere!!")).not.toBeNull();
    expect(temporaryPasswordProblem("NoSymbols12345")).not.toBeNull();
    expect(temporaryPasswordProblem("Temporary-Pass42")).toBeNull();
  });
  it("يمنع الإرسال ويشرح النقص قبل استيفاء السياسة", async () => {
    const fetchMock = vi.fn(); vi.stubGlobal("fetch", fetchMock);
    render(<TemporaryPasswordDialog user={user} onClose={vi.fn()} onDone={vi.fn()} />);
    await userEvent.setup().type(screen.getByLabelText("كلمة المرور المؤقتة"), "weakpass");
    expect(screen.getByRole("button", { name: "تعيين كلمة المرور" })).toBeDisabled();
    expect(screen.getByText(/ناقص: 12 حرفًا على الأقل/)).toBeVisible();
    expect(fetchMock).not.toHaveBeenCalled();
  });
  it("يرسل الإجراء ويعرض النجاح داخل النافذة دون إبقاء الكلمة", async () => {
    const fetchMock = vi.fn(async () => new Response(JSON.stringify({ must_change_password: true }), { status: 200 }));
    vi.stubGlobal("fetch", fetchMock);
    const onDone = vi.fn();
    render(<TemporaryPasswordDialog user={user} onClose={vi.fn()} onDone={onDone} />);
    const actor = userEvent.setup();
    await actor.type(screen.getByLabelText("كلمة المرور المؤقتة"), "Temporary-Pass42");
    await actor.click(screen.getByRole("button", { name: "تعيين كلمة المرور" }));
    expect(await screen.findByText(/عُيّنت كلمة المرور المؤقتة/)).toBeVisible();
    expect(fetchMock).toHaveBeenCalledWith("/api/admin/users/u1/action", expect.objectContaining({ method: "POST", body: JSON.stringify({ action: "set_temporary_password", temporary_password: "Temporary-Pass42" }) }));
    expect(onDone).toHaveBeenCalled();
    expect(screen.queryByDisplayValue("Temporary-Pass42")).not.toBeInTheDocument();
  });
  it("يعرض رفض الخادم بجانب الإجراء ويبقي المدخل للمحاولة", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => new Response(JSON.stringify({ message: "الحساب غير نشط؛ فعّله أو فك قفله أولاً ثم عيّن كلمة المرور" }), { status: 409 })));
    render(<TemporaryPasswordDialog user={user} onClose={vi.fn()} onDone={vi.fn()} />);
    const actor = userEvent.setup();
    await actor.type(screen.getByLabelText("كلمة المرور المؤقتة"), "Temporary-Pass42");
    await actor.click(screen.getByRole("button", { name: "تعيين كلمة المرور" }));
    expect(await screen.findByText("الحساب غير نشط؛ فعّله أو فك قفله أولاً ثم عيّن كلمة المرور")).toBeVisible();
    expect(screen.getByRole("button", { name: "تعيين كلمة المرور" })).toBeEnabled();
  });
});
