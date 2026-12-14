"use client";

import { useEffect, useState } from "react";
import { ArrowDown, ArrowUp, Crown } from "lucide-react";
import { Button } from "@/shared/ui/button";
import { Dialog } from "@/shared/ui/dialog";
import { InlineMessage } from "@/shared/ui/inline-message";

type Row = { user_id: string; full_name_ar: string; role_name_ar: string; is_leadership: boolean };

async function call<T>(contract: string, params: Record<string, unknown>): Promise<T> {
  const response = await fetch("/api/admin/academic-titles", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ contract, params }) });
  const body = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(body?.error?.message ?? body?.message ?? "تعذر تنفيذ العملية.");
  return (body?.data ?? body) as T;
}

/** The order the minutes print the council in. The chair stays first; the rapporteur and the members follow this list. */
export function MemberOrderDialog({ councilId, onClose }: { councilId: string; onClose: () => void }) {
  const [rows, setRows] = useState<Row[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [saved, setSaved] = useState(false);
  useEffect(() => {
    let current = true;
    call<Row[]>("get_member_display_order_v2", { p_unit_id: councilId }).then((list) => { if (current) setRows(list); }).catch((e: Error) => { if (current) setError(e.message); });
    return () => { current = false; };
  }, [councilId]);
  const move = (index: number, by: -1 | 1) => setRows((list) => {
    if (!list || !list[index + by] || list[index].is_leadership || list[index + by].is_leadership) return list;
    const next = [...list]; [next[index], next[index + by]] = [next[index + by], next[index]]; setSaved(false); return next;
  });
  async function save() {
    if (!rows) return;
    setSaving(true); setError(null);
    try { await call("set_member_display_order_v2", { p_unit_id: councilId, p_ordered_user_ids: rows.map((row) => row.user_id) }); setSaved(true); }
    catch (e) { setError(e instanceof Error ? e.message : "تعذر حفظ الترتيب."); }
    finally { setSaving(false); }
  }
  return <Dialog title="ترتيب الأعضاء في المحضر" description="يطبع المحضر الأعضاء بهذا الترتيب. رئيس المجلس أولاً دائماً، ويُرتَّب المقرر كبقية الأعضاء. ويمكن تعديل الترتيب لاجتماع بعينه قبل اعتماد محضره." size="lg" scrollContent closeDisabled={saving} onClose={onClose}
    footer={<><Button variant="secondary" disabled={saving} onClick={onClose}>إغلاق</Button><Button pending={saving} pendingLabel="جارٍ الحفظ…" disabled={!rows} onClick={() => void save()}>حفظ الترتيب</Button></>}>
    {error && <InlineMessage tone="error">{error}</InlineMessage>}
    {saved && <InlineMessage tone="success">حُفظ ترتيب الأعضاء، ويسري على المحاضر الجديدة.</InlineMessage>}
    {!rows && !error && <p role="status" className="m-0 text-q-ui text-q-text-2">جارٍ تحميل الأعضاء…</p>}
    {rows && <ol className="m-0 grid list-none gap-2 p-0">{rows.map((row, index) => <li key={row.user_id} className="flex items-center gap-3 rounded-q-control border border-q-border bg-q-surface px-3 py-2">
      <span className="w-6 text-center text-q-caption font-bold tabular-nums text-q-text-2">{index + 1}</span>
      <span className="min-w-0 flex-1"><strong className="block text-q-ui text-q-text">{row.full_name_ar}</strong><span className="text-q-caption text-q-text-2">{row.role_name_ar}</span></span>
      {row.is_leadership ? <span className="flex items-center gap-1 text-q-caption text-q-text-2"><Crown size={14} aria-hidden="true" />ثابت في الصدارة</span>
        : <span className="flex gap-1"><Button variant="ghost" aria-label={`رفع ${row.full_name_ar}`} disabled={saving || index === 0 || rows[index - 1].is_leadership} onClick={() => move(index, -1)}><ArrowUp size={16} aria-hidden="true" /></Button>
          <Button variant="ghost" aria-label={`خفض ${row.full_name_ar}`} disabled={saving || index === rows.length - 1} onClick={() => move(index, 1)}><ArrowDown size={16} aria-hidden="true" /></Button></span>}
    </li>)}</ol>}
  </Dialog>;
}
