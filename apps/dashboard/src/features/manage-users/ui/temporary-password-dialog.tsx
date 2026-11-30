"use client";

import { useState } from "react";
import { Button } from "@/shared/ui/button";
import { Dialog } from "@/shared/ui/dialog";
import { InlineMessage } from "@/shared/ui/inline-message";

/** The same rule the server enforces for every temporary password. */
export function temporaryPasswordProblem(password: string): string | null {
  if (password.length < 12) return "12 حرفًا على الأقل.";
  if (password.length > 128) return "128 حرفًا على الأكثر.";
  if (!/[A-Z]/.test(password) || !/[a-z]/.test(password)) return "يلزم حرف إنجليزي كبير وآخر صغير.";
  if (!/\d/.test(password)) return "يلزم رقم واحد على الأقل.";
  if (!/[^A-Za-z0-9]/.test(password)) return "يلزم رمز واحد على الأقل مثل ! أو @.";
  return null;
}

/** A system administrator gives a user a temporary password that only lets them choose a new one. */
export function TemporaryPasswordDialog({ user, onClose, onDone }: { user: { id: string; full_name_ar: string }; onClose: () => void; onDone: () => void }) {
  const [password, setPassword] = useState("");
  const [visible, setVisible] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [done, setDone] = useState(false);
  const problem = password ? temporaryPasswordProblem(password) : null;

  async function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy || done) return;
    const invalid = temporaryPasswordProblem(password);
    if (invalid) { setError(`كلمة المرور لا تطابق السياسة: ${invalid}`); return; }
    setBusy(true); setError(null);
    try {
      const response = await fetch(`/api/admin/users/${encodeURIComponent(user.id)}/action`, {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ action: "set_temporary_password", temporary_password: password }),
      });
      const body = await response.json().catch(() => ({}));
      if (!response.ok) throw new Error(typeof body.message === "string" ? body.message : "تعذر تعيين كلمة المرور المؤقتة.");
      setDone(true); setPassword("");
      onDone();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "تعذر تعيين كلمة المرور المؤقتة.");
    } finally { setBusy(false); }
  }

  return <Dialog title="تعيين كلمة مرور مؤقتة" description={user.full_name_ar} onClose={onClose} closeDisabled={busy}
    footer={done ? <Button onClick={onClose}>إغلاق</Button> : <>
      <Button variant="secondary" type="button" onClick={onClose} disabled={busy}>إلغاء</Button>
      <Button type="submit" form="temporary-password-form" disabled={busy || !password || Boolean(problem)}>{busy ? "جارٍ التعيين…" : "تعيين كلمة المرور"}</Button>
    </>}>
    {done
      ? <InlineMessage tone="success">عُيّنت كلمة المرور المؤقتة وأُلغيت جلسات المستخدم. أبلغه بها بطريقة آمنة؛ سيُطلب منه تغييرها عند أول دخول خلال 7 أيام.</InlineMessage>
      : <form id="temporary-password-form" onSubmit={submit} className="grid gap-3">
        <p className="m-0 text-q-caption leading-6 text-q-text-2">تُلغى جلسات المستخدم فورًا، ولا تصلح كلمة المرور المؤقتة إلا لاختيار كلمة جديدة عند الدخول. لا تُحفظ ولا تُعرض بعد الإغلاق.</p>
        <label className="grid gap-1 text-q-caption font-bold text-q-text-2">كلمة المرور المؤقتة
          <span className="flex gap-2">
            <input dir="ltr" type={visible ? "text" : "password"} autoComplete="new-password" value={password} disabled={busy}
              onChange={(event) => { setPassword(event.target.value); setError(null); }}
              aria-invalid={Boolean(problem)} aria-describedby="temporary-password-rule"
              className="h-11 min-w-0 flex-1 rounded-q-control border border-q-border bg-q-surface px-3 text-q-ui text-q-text" />
            <Button variant="secondary" type="button" onClick={() => setVisible((value) => !value)}>{visible ? "إخفاء" : "إظهار"}</Button>
          </span>
        </label>
        <p id="temporary-password-rule" className={problem ? "m-0 text-q-caption font-bold text-q-warning" : "m-0 text-q-caption text-q-text-2"}>
          {problem ? `ناقص: ${problem}` : "12 حرفًا على الأقل، بحرف كبير وصغير ورقم ورمز."}
        </p>
        {error && <InlineMessage tone="error">{error}</InlineMessage>}
      </form>}
  </Dialog>;
}
