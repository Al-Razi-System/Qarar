"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { ArrowDown, ArrowUp, CirclePlus, Pause, Pencil, Play, Trash2 } from "lucide-react";
import { Badge } from "@/shared/ui/badge";
import { Button } from "@/shared/ui/button";
import { Dialog } from "@/shared/ui/dialog";
import { InlineMessage } from "@/shared/ui/inline-message";
import { useConfirm } from "@/shared/ui/confirm-dialog";
import { domainLock, domainOrdinal, movedOrder, type TopicDomain } from "../model/topic-domains";

type Notice = { tone: "error" | "success"; text: string };

async function callDomains(contract: string, params: Record<string, unknown> = {}): Promise<{ items: TopicDomain[] } & Record<string, unknown>> {
  const response = await fetch("/api/admin/topic-domains", {
    method: "POST", headers: { "Content-Type": "application/json" }, cache: "no-store",
    body: JSON.stringify({ contract, params }),
  });
  const payload = await response.json().catch(() => null);
  if (!response.ok) throw new Error(payload?.error?.message ?? "تعذر تنفيذ العملية. أعد المحاولة بعد قليل.");
  return payload.data;
}

/** Manage the domains the agenda and the minutes follow: add, rename, order, stop and delete. */
export function TopicDomainsPanel() {
  const [domains, setDomains] = useState<TopicDomain[] | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [notice, setNotice] = useState<Notice | null>(null);
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [newName, setNewName] = useState("");
  const [renaming, setRenaming] = useState<{ domain: TopicDomain; name: string; error: string | null } | null>(null);
  const [confirm, confirmDialog] = useConfirm();
  const mounted = useRef(true);

  const load = useCallback(() => {
    setLoadError(null);
    callDomains("list_topic_domains_v2")
      .then((data) => { if (mounted.current) setDomains(data.items); })
      .catch((error: Error) => { if (mounted.current) setLoadError(error.message); });
  }, []);
  useEffect(() => { mounted.current = true; load(); return () => { mounted.current = false; }; }, [load]);

  async function run(key: string, contract: string, params: Record<string, unknown>, success: string): Promise<boolean> {
    setBusyKey(key); setNotice(null);
    try {
      const data = await callDomains(contract, params);
      // Every contract answers with the full list, except a save, which answers with the saved domain.
      if (Array.isArray(data.items)) setDomains(data.items);
      else setDomains((await callDomains("list_topic_domains_v2")).items);
      setNotice({ tone: "success", text: success });
      return true;
    } catch (error) {
      setNotice({ tone: "error", text: (error as Error).message });
      return false;
    } finally { setBusyKey(null); }
  }

  async function add() {
    if (await run("add", "save_topic_domain_v2", { p_domain_id: null, p_name_ar: newName.trim() }, "أُضيف المجال قبل «ما يستجد من أعمال».")) setNewName("");
  }
  async function saveRename() {
    if (!renaming) return;
    const name = renaming.name.trim();
    if (name.length < 2) { setRenaming({ ...renaming, error: "اكتب اسم المجال من حرفين على الأقل." }); return; }
    setBusyKey(`rename:${renaming.domain.id}`); setNotice(null);
    try {
      await callDomains("save_topic_domain_v2", { p_domain_id: renaming.domain.id, p_name_ar: name });
      setDomains((await callDomains("list_topic_domains_v2")).items);
      setRenaming(null);
      setNotice({ tone: "success", text: "تم تغيير اسم المجال." });
    } catch (error) {
      setRenaming((current) => current && { ...current, error: (error as Error).message });
    } finally { setBusyKey(null); }
  }
  async function remove(domain: TopicDomain) {
    if (!(await confirm(`حذف المجال «${domain.name_ar}» نهائياً؟ لا يمكن التراجع عن الحذف.`, { confirmLabel: "حذف المجال", danger: true }))) return;
    await run(`delete:${domain.id}`, "delete_topic_domain_v2", { p_domain_id: domain.id }, "حُذف المجال.");
  }

  if (loadError) return <div className="grid gap-3"><InlineMessage tone="error">{loadError}</InlineMessage><div><Button variant="secondary" onClick={load}>إعادة المحاولة</Button></div></div>;
  if (!domains) return <p className="m-0 text-q-body text-q-text-2" role="status">جاري تحميل المجالات…</p>;

  const busy = busyKey !== null;
  const ordered = [...domains].sort((a, b) => a.sort_order - b.sort_order);

  return <section aria-labelledby="topic-domains-title" className="grid gap-4">
    <div>
      <h2 id="topic-domains-title" className="m-0 text-q-title font-bold text-q-text">مجالات المواضيع</h2>
      <p className="m-0 mt-1 max-w-3xl text-q-body text-q-text-2">ترتيب المجالات هو ترتيب محاور جدول الأعمال والمحضر. «الافتتاح» أولاً و«ما يستجد من أعمال» أخيراً ولا يتغيّران.</p>
    </div>
    <form className="flex flex-wrap items-end gap-3" onSubmit={(event) => { event.preventDefault(); void add(); }}>
      <label className="grid min-w-64 flex-1 gap-1 text-q-ui font-semibold text-q-text">
        اسم مجال جديد
        <input value={newName} maxLength={200} disabled={busy} onChange={(event) => setNewName(event.target.value)} placeholder="مثال: الشؤون القانونية"
          className="min-h-11 rounded-q-control border border-q-border bg-q-surface px-3 text-q-body text-q-text" />
      </label>
      <Button type="submit" pending={busyKey === "add"} pendingLabel="جاري الإضافة…" disabled={busy || newName.trim().length < 2}><CirclePlus size={18} />إضافة مجال</Button>
      {newName.trim().length < 2 && <span className="text-q-caption text-q-text-2">اكتب حرفين على الأقل لتفعيل الإضافة.</span>}
    </form>
    {notice && <InlineMessage tone={notice.tone}>{notice.text}</InlineMessage>}
    <ol className="m-0 grid list-none gap-2 p-0">
      {ordered.map((domain, index) => {
        const position = index + 1;
        const lock = domainLock(domain);
        const up = movedOrder(domains, domain.id, -1);
        const down = movedOrder(domains, domain.id, 1);
        const rowBusy = busyKey?.endsWith(domain.id) ?? false;
        return <li key={domain.id} className={`grid gap-3 rounded-q-card border border-q-border bg-q-surface p-4 ${domain.is_active ? "" : "opacity-80"}`}>
          <div className="flex flex-wrap items-center gap-3">
            <span className="min-w-16 text-q-ui font-bold text-q-link">{domainOrdinal(position)}</span>
            <strong className="text-q-body text-q-text">{domain.name_ar}</strong>
            {domain.is_system && <Badge tone="info">نظامي</Badge>}
            {!domain.is_active && <Badge tone="warning">موقوف</Badge>}
            <span className="text-q-caption text-q-text-2">{domain.type_count === 0 ? "بلا تصنيفات" : `${domain.type_count} من التصنيفات`}</span>
          </div>
          {domain.is_system
            ? <p className="m-0 text-q-caption text-q-text-2">{domain.system_key === "opening" ? "يُضاف تلقائياً لكل اجتماع ويحوي إقرار جدول الأعمال والمحضر السابق ومتابعة القرارات." : "يستقبل ما يُضاف أثناء الاجتماع."} لا يُعدَّل ولا يُنقل ولا يُحذف.</p>
            : <div className="flex flex-wrap items-center gap-2">
              <Button variant="ghost" aria-label={`رفع «${domain.name_ar}» خطوة`} disabled={busy || !up} onClick={() => up && void run(`move:${domain.id}`, "reorder_topic_domains_v2", { p_ordered_ids: up }, "تغيّر الترتيب.")}><ArrowUp size={16} />أعلى</Button>
              <Button variant="ghost" aria-label={`خفض «${domain.name_ar}» خطوة`} disabled={busy || !down} onClick={() => down && void run(`move:${domain.id}`, "reorder_topic_domains_v2", { p_ordered_ids: down }, "تغيّر الترتيب.")}><ArrowDown size={16} />أسفل</Button>
              <Button variant="ghost" aria-label={`إعادة تسمية «${domain.name_ar}»`} disabled={busy} onClick={() => setRenaming({ domain, name: domain.name_ar, error: null })}><Pencil size={16} />إعادة تسمية</Button>
              <Button variant="ghost" aria-label={`${domain.is_active ? "إيقاف" : "استئناف"} «${domain.name_ar}»`} pending={rowBusy && busyKey?.startsWith("active")} pendingLabel="جاري التنفيذ…" disabled={busy || (domain.is_active && domain.type_count > 0)}
                onClick={() => void run(`active:${domain.id}`, "set_topic_domain_active_v2", { p_domain_id: domain.id, p_active: !domain.is_active }, domain.is_active ? "أُوقف المجال." : "استؤنف المجال.")}>
                {domain.is_active ? <><Pause size={16} />إيقاف</> : <><Play size={16} />استئناف</>}</Button>
              <Button variant="ghost" aria-label={`حذف «${domain.name_ar}»`} disabled={busy || domain.type_count > 0} onClick={() => void remove(domain)}><Trash2 size={16} />حذف</Button>
              {lock && <span className="text-q-caption text-q-text-2">لا يُحذف ولا يُوقف: {lock}</span>}
              {!up && !down && !lock && <span className="text-q-caption text-q-text-2">المجال الوحيد القابل للترتيب.</span>}
            </div>}
        </li>;
      })}
    </ol>
    {renaming && <Dialog title="إعادة تسمية المجال" onClose={() => setRenaming(null)} closeDisabled={busyKey?.startsWith("rename") ?? false} footer={<>
      {renaming.error && <InlineMessage tone="error" className="me-auto">{renaming.error}</InlineMessage>}
      <Button variant="secondary" disabled={busyKey?.startsWith("rename")} onClick={() => setRenaming(null)}>إلغاء</Button>
      <Button pending={busyKey?.startsWith("rename")} pendingLabel="جاري الحفظ…" onClick={() => void saveRename()}>حفظ الاسم</Button></>}>
      <label className="grid gap-1 text-q-ui font-semibold text-q-text">
        اسم المجال
        <input value={renaming.name} maxLength={200} autoFocus onChange={(event) => setRenaming({ ...renaming, name: event.target.value, error: null })}
          className="min-h-11 rounded-q-control border border-q-border bg-q-surface px-3 text-q-body text-q-text" />
      </label>
    </Dialog>}
    {confirmDialog}
  </section>;
}
