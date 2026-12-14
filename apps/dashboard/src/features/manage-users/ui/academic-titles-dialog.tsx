"use client";

import { useEffect, useState } from "react";
import { Button } from "@/shared/ui/button";
import { Dialog } from "@/shared/ui/dialog";
import { InlineMessage } from "@/shared/ui/inline-message";

type Title = { id: string; label_ar: string; is_active: boolean; user_count: number };

async function call<T>(contract: string, params: Record<string, unknown> = {}): Promise<T> {
  const response = await fetch("/api/admin/academic-titles", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ contract, params }) });
  const body = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(body?.error?.message ?? body?.message ?? "تعذر تنفيذ العملية.");
  return (body?.data ?? body) as T;
}

/** The list the user's «اللقب العلمي» is chosen from: one spelling per title, kept by the system administrator. */
export function AcademicTitlesDialog({ onClose }: { onClose: () => void }) {
  const [titles, setTitles] = useState<Title[] | null>(null);
  const [label, setLabel] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [pending, setPending] = useState<string | null>(null);
  const reload = () => call<Title[]>("list_academic_titles_v2").then(setTitles).catch((e: Error) => setError(e.message));
  useEffect(() => { void reload(); }, []);
  async function run(key: string, params: Record<string, unknown>) {
    setPending(key); setError(null);
    try { await call("save_academic_title_v2", params); if (key === "add") setLabel(""); await reload(); }
    catch (e) { setError(e instanceof Error ? e.message : "تعذر حفظ اللقب."); }
    finally { setPending(null); }
  }
  return <Dialog title="الألقاب العلمية" description="تظهر الألقاب قبل الأسماء في المحاضر. اللقب خاصية للشخص ولا يتغير بين المجالس." size="md" scrollContent closeDisabled={Boolean(pending)} onClose={onClose}
    footer={<Button variant="secondary" onClick={onClose}>إغلاق</Button>}>
    {error && <InlineMessage tone="error">{error}</InlineMessage>}
    <form className="flex gap-2" onSubmit={(event) => { event.preventDefault(); if (label.trim()) void run("add", { p_title_id: null, p_label_ar: label.trim(), p_sort_order: null, p_is_active: true }); }}>
      <input aria-label="لقب جديد" value={label} maxLength={30} onChange={(event) => setLabel(event.target.value)} placeholder="مثال: أ.د." className="min-h-11 min-w-0 flex-1 rounded-q-control border border-q-border bg-q-surface px-3 outline-none focus:border-q-primary" />
      <Button type="submit" pending={pending === "add"} pendingLabel="جارٍ الإضافة…" disabled={!label.trim()}>إضافة</Button>
    </form>
    {!titles && !error && <p role="status" className="m-0 text-q-ui text-q-text-2">جارٍ تحميل الألقاب…</p>}
    {titles && titles.length === 0 && <p className="m-0 text-q-ui text-q-text-2">لا توجد ألقاب بعد.</p>}
    {titles && <ul className="m-0 grid list-none gap-2 p-0">{titles.map((t) => <li key={t.id} className="flex items-center gap-3 rounded-q-control border border-q-border bg-q-surface px-3 py-2">
      <strong className="flex-1 text-q-ui text-q-text">{t.label_ar}</strong>
      <span className="text-q-caption text-q-text-2">{t.user_count} مستخدم</span>
      <Button variant="secondary" pending={pending === t.id} pendingLabel="…" onClick={() => void run(t.id, { p_title_id: t.id, p_label_ar: t.label_ar, p_sort_order: null, p_is_active: !t.is_active })}>{t.is_active ? "إيقاف" : "تفعيل"}</Button>
    </li>)}</ul>}
  </Dialog>;
}
