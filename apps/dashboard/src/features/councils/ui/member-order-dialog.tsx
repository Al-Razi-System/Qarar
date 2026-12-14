"use client";

import { useEffect, useRef, useState, type KeyboardEvent, type PointerEvent } from "react";
import { Crown, GripVertical } from "lucide-react";
import { Button } from "@/shared/ui/button";
import { Dialog } from "@/shared/ui/dialog";
import { InlineMessage } from "@/shared/ui/inline-message";
import { cn } from "@/shared/lib/utils";

type Row = { user_id: string; full_name_ar: string; role_name_ar: string; is_leadership: boolean };

async function call<T>(contract: string, params: Record<string, unknown>): Promise<T> {
  const response = await fetch("/api/admin/academic-titles", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ contract, params }) });
  const body = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(body?.error?.message ?? body?.message ?? "تعذر تنفيذ العملية.");
  return (body?.data ?? body) as T;
}

const position = (n: number) => n.toLocaleString("ar-SA-u-nu-latn");

/** Moves the row at `from` so it ends at `to`; the chair row never moves and nothing goes above it. */
function moved(list: Row[], from: number, to: number) {
  const fixed = list.filter((row) => row.is_leadership).length;
  const target = Math.min(Math.max(to, fixed), list.length - 1);
  if (from === target || !list[from] || list[from].is_leadership) return list;
  const next = [...list];
  const [item] = next.splice(from, 1);
  next.splice(target, 0, item);
  return next;
}

/**
 * The order the minutes print the council in. The chair stays first; everyone else, the rapporteur included, is dragged by
 * the handle (mouse or touch) or moved with the arrow keys on the focused handle.
 */
export function MemberOrderDialog({ councilId, onClose }: { councilId: string; onClose: () => void }) {
  const [rows, setRows] = useState<Row[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [saved, setSaved] = useState(false);
  const [dragId, setDragId] = useState<string | null>(null);
  const [announcement, setAnnouncement] = useState("");
  const items = useRef(new Map<string, HTMLLIElement>());

  useEffect(() => {
    let current = true;
    call<Row[]>("get_member_display_order_v2", { p_unit_id: councilId }).then((list) => { if (current) setRows(list); }).catch((e: Error) => { if (current) setError(e.message); });
    return () => { current = false; };
  }, [councilId]);

  function apply(next: Row[], userId: string) {
    if (next === rows) return;
    setRows(next);
    setSaved(false);
    const row = next.find((r) => r.user_id === userId);
    setAnnouncement(`${row?.full_name_ar ?? ""} في الموضع ${position(next.findIndex((r) => r.user_id === userId) + 1)}`);
  }

  function onPointerDown(event: PointerEvent<HTMLButtonElement>, userId: string) {
    if (saving) return;
    event.preventDefault();
    event.currentTarget.setPointerCapture?.(event.pointerId);
    setDragId(userId);
  }
  function onPointerMove(event: PointerEvent<HTMLButtonElement>) {
    if (!dragId || !rows) return;
    const from = rows.findIndex((r) => r.user_id === dragId);
    // The new place is the number of other rows whose middle lies above the pointer.
    let to = 0;
    for (const row of rows) {
      if (row.user_id === dragId) continue;
      const rect = items.current.get(row.user_id)?.getBoundingClientRect();
      if (rect && event.clientY > rect.top + rect.height / 2) to += 1;
    }
    apply(moved(rows, from, to), dragId);
  }
  function endDrag() { setDragId(null); }

  function onKeyDown(event: KeyboardEvent<HTMLButtonElement>, index: number) {
    if (!rows || saving) return;
    const by = event.key === "ArrowUp" ? -1 : event.key === "ArrowDown" ? 1 : 0;
    if (!by) return;
    event.preventDefault();
    const userId = rows[index].user_id;
    apply(moved(rows, index, index + by), userId);
    requestAnimationFrame(() => items.current.get(userId)?.querySelector<HTMLButtonElement>("[data-handle]")?.focus());
  }

  async function save() {
    if (!rows) return;
    setSaving(true); setError(null);
    try { await call("set_member_display_order_v2", { p_unit_id: councilId, p_ordered_user_ids: rows.map((row) => row.user_id) }); setSaved(true); }
    catch (e) { setError(e instanceof Error ? e.message : "تعذر حفظ الترتيب."); }
    finally { setSaving(false); }
  }

  return <Dialog title="ترتيب الأعضاء في المحضر" description="اسحب العضو من المقبض إلى موضعه. رئيس المجلس أولاً دائماً، ويُرتَّب المقرر كبقية الأعضاء. ويمكن تعديل الترتيب لاجتماع بعينه قبل اعتماد محضره." size="lg" scrollContent closeDisabled={saving} onClose={onClose}
    footer={<><Button variant="secondary" disabled={saving} onClick={onClose}>إغلاق</Button><Button pending={saving} pendingLabel="جارٍ الحفظ…" disabled={!rows} onClick={() => void save()}>حفظ الترتيب</Button></>}>
    {error && <InlineMessage tone="error">{error}</InlineMessage>}
    {saved && <InlineMessage tone="success">حُفظ ترتيب الأعضاء، ويسري على المحاضر الجديدة.</InlineMessage>}
    <p aria-live="polite" className="sr-only">{announcement}</p>
    {!rows && !error && <p role="status" className="m-0 text-q-ui text-q-text-2">جارٍ تحميل الأعضاء…</p>}
    {rows && <ol className="m-0 grid list-none gap-2 p-0">{rows.map((row, index) => {
      const dragging = row.user_id === dragId;
      return <li key={row.user_id} ref={(node) => { if (node) items.current.set(row.user_id, node); else items.current.delete(row.user_id); }}
        className={cn("flex items-center gap-3 rounded-q-control border bg-q-surface px-3 py-2 transition-shadow",
          dragging ? "relative z-10 border-q-primary shadow-lg ring-2 ring-q-primary" : "border-q-border",
          row.is_leadership && "bg-q-surface-2")}>
        {row.is_leadership
          ? <span className="grid h-9 w-9 shrink-0 place-items-center text-q-text-2" aria-hidden="true"><Crown size={18} /></span>
          : <button type="button" data-handle aria-label={`نقل ${row.full_name_ar}، الموضع ${position(index + 1)}. اسحب أو استخدم سهمي الأعلى والأسفل`}
            disabled={saving}
            onPointerDown={(event) => onPointerDown(event, row.user_id)} onPointerMove={onPointerMove} onPointerUp={endDrag} onPointerCancel={endDrag}
            onKeyDown={(event) => onKeyDown(event, index)}
            className={cn("grid h-9 w-9 shrink-0 touch-none place-items-center rounded-q-control text-q-text-2 hover:bg-q-surface-2 hover:text-q-text focus-visible:outline focus-visible:outline-2 focus-visible:outline-q-primary",
              dragging ? "cursor-grabbing" : "cursor-grab")}>
            <GripVertical size={18} aria-hidden="true" />
          </button>}
        <span className="w-6 text-center text-q-caption font-bold tabular-nums text-q-text-2">{position(index + 1)}</span>
        <span className="min-w-0 flex-1"><strong className="block text-q-ui text-q-text">{row.full_name_ar}</strong><span className="text-q-caption text-q-text-2">{row.role_name_ar}</span></span>
        {row.is_leadership && <span className="text-q-caption text-q-text-2">ثابت في الصدارة</span>}
      </li>;
    })}</ol>}
  </Dialog>;
}
