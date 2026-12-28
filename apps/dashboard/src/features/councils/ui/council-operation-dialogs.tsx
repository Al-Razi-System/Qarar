"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { AlertTriangle, CalendarClock, GitBranch, Pencil, UserPlus, UsersRound, X } from "lucide-react";
import type { CouncilMembership, ReferenceOption, RoleOption, UserOption } from "../model/types";

const field = "h-11 w-full rounded-q-control border border-q-border bg-q-surface px-3 text-q-caption outline-none focus:border-q-primary focus:ring-4 focus:ring-q-focus";

function Shell({ title, description, icon: Icon, danger = false, busy = false, children, onClose }: { title: string; description: string; icon: typeof AlertTriangle; danger?: boolean; busy?: boolean; children: React.ReactNode; onClose: () => void }) {
  return <div className="fixed inset-0 z-50 grid place-items-center overflow-y-auto bg-q-scrim p-4 backdrop-blur-sm" role="dialog" aria-modal="true"><div className="max-h-[calc(100dvh-2rem)] w-full max-w-lg overflow-y-auto rounded-q-card bg-q-surface shadow-sm"><header className="flex items-start gap-3 border-b border-q-border p-5"><span className={`grid h-11 w-11 shrink-0 place-items-center rounded-q-card ${danger ? "bg-q-danger-soft text-q-danger" : "bg-q-surface-2 text-q-primary"}`}><Icon size={20} /></span><div><h2 className="text-q-ui font-black text-q-text-2">{title}</h2><p className="mt-1 text-q-caption leading-5 text-q-text-2">{description}</p></div><button type="button" onClick={onClose} disabled={busy} className="mr-auto text-q-text-2" aria-label="إغلاق"><X size={19} /></button></header>{children}</div></div>;
}

export function ReasonDialog({ title, description, confirmLabel, danger, reasonRequired = true, onClose, onConfirm }: { title: string; description: string; confirmLabel: string; danger?: boolean; /** False for an action that needs no reason (activation): only the confirmation is asked. */ reasonRequired?: boolean; onClose: () => void; onConfirm: (reason: string) => Promise<void> }) {
  const [reason, setReason] = useState(""); const [saving, setSaving] = useState(false); const [error, setError] = useState("");
  async function submit(e: React.FormEvent) { e.preventDefault(); setSaving(true); setError(""); try { await onConfirm(reason); onClose(); } catch (x) { setError(x instanceof Error ? x.message : "تعذر تنفيذ الإجراء."); } finally { setSaving(false); } }
  return <Shell title={title} description={description} icon={AlertTriangle} danger={danger} onClose={onClose}><form onSubmit={submit}><div className="p-5">{error && <p className="mb-3 rounded-q-control bg-q-danger-soft p-3 text-q-caption font-bold text-q-danger">{error}</p>}{reasonRequired && <><label className="text-q-caption font-black text-q-text-2">سبب الإجراء *</label><textarea required minLength={5} rows={4} value={reason} onChange={(e) => setReason(e.target.value)} className={`${field} mt-2 h-auto py-3`} placeholder="اكتب سبباً واضحاً يظهر في سجل التدقيق..." /></>}</div><Footer saving={saving} onClose={onClose} label={confirmLabel} danger={danger} /></form></Shell>;
}

export function MoveCouncilDialog({ parents, currentId, onClose, onConfirm }: { parents: ReferenceOption[]; currentId: string; onClose: () => void; onConfirm: (parentId: string | null, reason: string) => Promise<void> }) {
  const [parent, setParent] = useState(""); const [reason, setReason] = useState(""); const [saving, setSaving] = useState(false); const [error, setError] = useState("");
  async function submit(e: React.FormEvent) { e.preventDefault(); setSaving(true); setError(""); try { await onConfirm(parent || null, reason); onClose(); } catch (x) { setError(x instanceof Error ? x.message : "تعذر نقل المجلس."); } finally { setSaving(false); } }
  return <Shell title="نقل المجلس داخل الهيكل" description="سيتم تحديث مستوى المجلس وجميع المجالس التابعة مع منع العلاقات الدائرية." icon={GitBranch} onClose={onClose}><form onSubmit={submit}><div className="space-y-4 p-5">{error && <p className="rounded-q-control bg-q-danger-soft p-3 text-q-caption font-bold text-q-danger">{error}</p>}<label className="block text-q-caption font-black text-q-text-2">الوحدة الأب الجديدة<select value={parent} onChange={(e) => setParent(e.target.value)} className={`${field} mt-2`}><option value="">جذر الهيكل</option>{parents.filter((p) => p.id !== currentId).map((p) => <option key={p.id} value={p.id}>{p.name_ar}</option>)}</select></label><label className="block text-q-caption font-black text-q-text-2">سبب النقل *<textarea required minLength={5} rows={3} value={reason} onChange={(e) => setReason(e.target.value)} className={`${field} mt-2 h-auto py-3`} /></label></div><Footer saving={saving} onClose={onClose} label="اعتماد النقل" /></form></Shell>;
}

export function MemberDialog({ users, excludedUserIds = [], roles, onClose, onConfirm }: { users: UserOption[]; excludedUserIds?: string[]; roles: RoleOption[]; onClose: () => void; onConfirm: (value: { userIds: string[]; roleId: string; title: string; start: string; end: string | null }) => Promise<void> }) {
  const membershipRoles = roles.filter((role) => role.role_scope === "governance_unit" && !["council_chair", "council_rapporteur"].includes(role.code));
  const excluded = useMemo(() => new Set(excludedUserIds), [excludedUserIds]);
  const initialUsers = useMemo(() => users.filter((user) => !excluded.has(user.id)), [excluded, users]);
  const today = new Date().toISOString().slice(0, 10); const [picked, setPicked] = useState<UserOption[]>([]); const [roleId, setRoleId] = useState(""); const [title, setTitle] = useState("عضو مجلس"); const [start, setStart] = useState(today); const [end, setEnd] = useState(""); const [saving, setSaving] = useState(false); const [error, setError] = useState("");
  const [userQuery, setUserQuery] = useState(""); const [availableUsers, setAvailableUsers] = useState(initialUsers); const [loadingUsers, setLoadingUsers] = useState(false); const [userLoadError, setUserLoadError] = useState("");
  const visibleUsers = userQuery.trim() ? availableUsers : initialUsers;

  useEffect(() => {
    if (!userQuery.trim()) return;
    const controller = new AbortController();
    const timer = window.setTimeout(async () => {
      setLoadingUsers(true); setUserLoadError("");
      try {
        const params = new URLSearchParams({ offset: "0", query: userQuery.trim() });
        const response = await fetch(`/api/admin/users?${params.toString()}`, { signal: controller.signal });
        const payload = await response.json().catch(() => ({})) as { items?: UserOption[]; message?: string };
        if (!response.ok) throw new Error(payload.message || "تعذر تحميل المستخدمين حالياً.");
        const nextUsers = (payload.items ?? []).filter((user) => !excluded.has(user.id));
        setAvailableUsers(nextUsers);
      } catch (cause) {
        if (controller.signal.aborted) return;
        setUserLoadError(cause instanceof Error ? cause.message : "تعذر تحميل المستخدمين حالياً.");
      } finally {
        if (!controller.signal.aborted) setLoadingUsers(false);
      }
    }, 300);
    return () => { window.clearTimeout(timer); controller.abort(); };
  }, [excluded, initialUsers, userQuery]);

  async function submit(e: React.FormEvent) { e.preventDefault(); if (saving || picked.length === 0 || !roleId) return; setSaving(true); setError(""); try { await onConfirm({ userIds: picked.map((user) => user.id), roleId, title, start, end: end || null }); onClose(); } catch (x) { setError(x instanceof Error ? x.message : "تعذر إضافة العضو."); } finally { setSaving(false); } }
  return <Shell title="إضافة أعضاء إلى المجلس" description="ابحث في جميع مستخدمي المنظمة، واختر عضواً أو أكثر، ثم حدد فترة العضوية. الرئيس والمقرر يعينان من إجراء القيادة المنفصل." icon={UserPlus} onClose={onClose}><form onSubmit={submit}><div className="grid gap-4 p-5 sm:grid-cols-2">{error && <p role="alert" className="sm:col-span-2 rounded-q-control bg-q-danger-soft p-3 text-q-caption font-bold text-q-danger">{error}</p>}<div className="sm:col-span-2"><Label text="البحث عن مستخدم"><input value={userQuery} onChange={(e) => { const value = e.target.value; setUserQuery(value); setUserLoadError(""); if (!value.trim()) { setLoadingUsers(false); } }} className={field} placeholder="ابحث بالاسم، البريد أو الرقم الوظيفي..." /></Label><p className="mt-1 text-q-caption text-q-text-2">اكتب جزءاً من الاسم أو البريد للوصول إلى مستخدم خارج القائمة الأولية.</p></div>{userLoadError && <p role="alert" className="sm:col-span-2 rounded-q-control border border-q-danger bg-q-danger-soft p-3 text-q-caption font-bold text-q-danger">{userLoadError}</p>}{!loadingUsers && !visibleUsers.length && <p className="sm:col-span-2 rounded-q-control border border-q-warning bg-q-warning-soft p-3 text-q-caption font-bold text-q-warning">{userQuery.trim() ? "لا يوجد مستخدم متاح يطابق البحث. تحقق من الاسم أو البريد." : "لا يوجد مستخدم متاح في القائمة الأولية. استخدم البحث للوصول إلى بقية المستخدمين."}</p>}<div className="sm:col-span-2"><p className="m-0 text-q-caption font-black text-q-text-2">المستخدمون{picked.length > 0 && <span className="ms-2 rounded-full bg-q-surface-2 px-2 py-0.5 text-q-primary">{picked.length} محدد</span>}</p>
    {picked.length > 0 && <div aria-label="المستخدمون المحددون" className="mt-2 flex flex-wrap gap-2">{picked.map((user) => <button key={user.id} type="button" onClick={() => setPicked((current) => current.filter((item) => item.id !== user.id))} className="rounded-full border border-q-primary bg-q-surface-2 px-3 py-1 text-q-caption font-bold text-q-primary">{user.full_name_ar} ×</button>)}</div>}
    <ul role="group" aria-label="نتائج المستخدمين" className="m-0 mt-2 max-h-52 list-none overflow-y-auto rounded-q-control border border-q-border p-1">{loadingUsers ? <li className="p-3 text-q-caption text-q-text-2">جارٍ البحث...</li> : visibleUsers.map((u) => { const on = picked.some((item) => item.id === u.id); return <li key={u.id}><label className="flex cursor-pointer items-center gap-3 rounded-q-control px-3 py-2 text-q-ui hover:bg-q-surface-2"><input type="checkbox" checked={on} onChange={(e) => setPicked((current) => e.target.checked ? [...current, u] : current.filter((item) => item.id !== u.id))} className="h-4 w-4" /><span className="min-w-0"><strong className="block text-q-text-2">{u.full_name_ar}</strong><span className="text-q-caption text-q-text-2">{u.email}</span></span></label></li>; })}</ul></div><Label text="نوع العضوية"><select required disabled={!membershipRoles.length} value={roleId} onChange={(e) => setRoleId(e.target.value)} className={`${field} disabled:bg-q-neutral-soft`}><option value="">اختر نوع العضوية</option>{membershipRoles.map((role) => <option key={role.id} value={role.id}>{role.name_ar}</option>)}</select></Label><Label text="المسمى داخل المجلس"><input required value={title} onChange={(e) => setTitle(e.target.value)} className={field} /></Label><Label text="تاريخ البداية"><input required type="date" value={start} onChange={(e) => setStart(e.target.value)} className={field} /></Label><Label text="تاريخ النهاية (اختياري)"><input type="date" min={start} value={end} onChange={(e) => setEnd(e.target.value)} className={field} /></Label></div><Footer saving={saving} onClose={onClose} label={picked.length > 1 ? `إضافة ${picked.length} أعضاء` : "إضافة العضو"} disabled={loadingUsers || picked.length === 0 || !roleId || !membershipRoles.length} /></form></Shell>;
}

/**
 * The people who can be appointed chair or rapporteur: each effective non-leadership member once, by name.
 * Built from the council roster so a member beyond the preloaded user page is still offered; a user the
 * organisation list knows as inactive is left out.
 */
export function leadershipCandidates(members: CouncilMembership[], users: UserOption[]) {
  const inactive = new Set(users.filter((user) => user.status && user.status !== "active").map((user) => user.id));
  const seen = new Map<string, { id: string; full_name_ar: string }>();
  for (const m of members) {
    if (!m.is_effective || ["council_chair", "council_rapporteur"].includes(m.role_code) || inactive.has(m.user_id) || seen.has(m.user_id)) continue;
    seen.set(m.user_id, { id: m.user_id, full_name_ar: m.full_name_ar });
  }
  return [...seen.values()].sort((a, b) => a.full_name_ar.localeCompare(b.full_name_ar, "ar"));
}

export function LeadershipDialog({ users, members, onClose, onConfirm }: { users: UserOption[]; members: CouncilMembership[]; onClose: () => void; onConfirm: (chair: string, rapporteur: string, date: string, reason: string) => Promise<void> }) {
  // Every effective member of the council, read from the council's own roster, not from the first page of users.
  const candidates = leadershipCandidates(members, users); const today = new Date().toISOString().slice(0, 10); const [chair, setChair] = useState(""); const [rapporteur, setRapporteur] = useState(""); const [date, setDate] = useState(today); const [reason, setReason] = useState(""); const [saving, setSaving] = useState(false); const [error, setError] = useState(""); const busy = useRef(false);
  async function submit(e: React.FormEvent) { e.preventDefault(); if (busy.current || (!chair && !rapporteur)) return; busy.current = true; setSaving(true); setError(""); try { await onConfirm(chair, rapporteur, date, reason); onClose(); } catch (x) { setError(x instanceof Error ? x.message : "تعذر تعيين القيادة."); } finally { busy.current = false; setSaving(false); } }
  return <Shell title="تعيين قيادة المجلس" description="اختر الرئيس أو المقرر أو كليهما. ترك أحدهما فارغاً يحفظ تعيينه الحالي." icon={UsersRound} busy={saving} onClose={() => { if (!busy.current) onClose(); }}><form onSubmit={submit}><div className="space-y-4 p-5">{error && <p role="alert" className="rounded-q-control bg-q-danger-soft p-3 text-q-caption font-bold text-q-danger">{error}</p>}{!candidates.length && <p className="rounded-q-control border border-q-warning bg-q-warning-soft p-3 text-q-caption font-bold text-q-warning">أضف أعضاء فعالين أولاً قبل تعيين القيادة.</p>}<Label text="رئيس المجلس"><select disabled={saving || !candidates.length} value={chair} onChange={(e) => setChair(e.target.value)} className={field}><option value="">اختر الرئيس</option>{candidates.map((u) => <option key={u.id} value={u.id}>{u.full_name_ar}</option>)}</select></Label><Label text="مقرر المجلس"><select disabled={saving || !candidates.length} value={rapporteur} onChange={(e) => setRapporteur(e.target.value)} className={field}><option value="">اختر المقرر</option>{candidates.map((u) => <option key={u.id} value={u.id}>{u.full_name_ar}</option>)}</select></Label><Label text="تاريخ السريان"><input required type="date" value={date} onChange={(e) => setDate(e.target.value)} className={field} /></Label><Label text="سبب التعيين"><textarea required minLength={5} rows={3} value={reason} onChange={(e) => setReason(e.target.value)} className={`${field} h-auto py-3`} /></Label></div><Footer saving={saving} onClose={onClose} label="اعتماد القيادة" disabled={!chair && !rapporteur} /></form></Shell>;
}

export function EditMembershipDialog({ membership, onClose, onConfirm }: { membership: CouncilMembership; onClose: () => void; onConfirm: (value: { title: string; start: string; end: string | null }) => Promise<void> }) {
  const [title, setTitle] = useState(membership.membership_title ?? "");
  const [start, setStart] = useState(membership.start_date);
  const [end, setEnd] = useState(membership.end_date ?? "");
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  async function submit(e: React.FormEvent) { e.preventDefault(); setSaving(true); setError(""); try { await onConfirm({ title, start, end: end || null }); onClose(); } catch (x) { setError(x instanceof Error ? x.message : "تعذر تعديل العضوية."); } finally { setSaving(false); } }
  return <Shell title="تعديل بيانات العضوية" description={`تحديث المسمى وفترة عضوية ${membership.full_name_ar} دون تغيير المستخدم أو الدور.`} icon={Pencil} onClose={onClose}><form onSubmit={submit}><div className="space-y-4 p-5">{error && <p className="rounded-q-control bg-q-danger-soft p-3 text-q-caption font-bold text-q-danger">{error}</p>}<div className="rounded-q-control border border-q-border bg-q-bg p-3"><strong className="block text-q-caption text-q-text-2">{membership.full_name_ar}</strong><span className="mt-1 block text-q-caption text-q-text-2">{membership.role_name_ar}</span></div><Label text="المسمى داخل المجلس"><input required value={title} onChange={(e) => setTitle(e.target.value)} className={field} /></Label><div className="grid gap-4 sm:grid-cols-2"><Label text="تاريخ البداية"><input required type="date" value={start} onChange={(e) => setStart(e.target.value)} className={field} /></Label><Label text="تاريخ النهاية (اختياري)"><input type="date" min={start} value={end} onChange={(e) => setEnd(e.target.value)} className={field} /></Label></div></div><Footer saving={saving} onClose={onClose} label="حفظ العضوية" /></form></Shell>;
}

export function EndMembershipDialog({ membership, onClose, onConfirm }: { membership: CouncilMembership; onClose: () => void; onConfirm: (endDate: string, reason: string) => Promise<void> }) {
  const today = new Date().toISOString().slice(0, 10);
  const [endDate, setEndDate] = useState(today < membership.start_date ? membership.start_date : today);
  const [reason, setReason] = useState("");
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  async function submit(e: React.FormEvent) { e.preventDefault(); setSaving(true); setError(""); try { await onConfirm(endDate, reason); onClose(); } catch (x) { setError(x instanceof Error ? x.message : "تعذر إنهاء العضوية."); } finally { setSaving(false); } }
  return <Shell title="إنهاء عضوية المجلس" description={`سينتهي وصول ${membership.full_name_ar} المرتبط بهذه العضوية في التاريخ المحدد، مع الاحتفاظ بالسجل.`} icon={CalendarClock} danger onClose={onClose}><form onSubmit={submit}><div className="space-y-4 p-5">{error && <p className="rounded-q-control bg-q-danger-soft p-3 text-q-caption font-bold text-q-danger">{error}</p>}<Label text="تاريخ الإنهاء"><input required type="date" min={membership.start_date} value={endDate} onChange={(e) => setEndDate(e.target.value)} className={field} /></Label><Label text="سبب الإنهاء"><textarea required minLength={5} rows={3} value={reason} onChange={(e) => setReason(e.target.value)} className={`${field} h-auto py-3`} placeholder="اكتب سبباً واضحاً لسجل التدقيق..." /></Label></div><Footer saving={saving} onClose={onClose} label="إنهاء العضوية" danger /></form></Shell>;
}

function Label({ text, children }: { text: string; children: React.ReactNode }) { return <label className="block text-q-caption font-black text-q-text-2"><span className="mb-2 block">{text}</span>{children}</label>; }
function Footer({ saving, onClose, label, danger, disabled = false }: { saving: boolean; onClose: () => void; label: string; danger?: boolean; disabled?: boolean }) { return <footer className="flex justify-end gap-3 border-t border-q-border bg-q-bg px-5 py-4"><button type="button" onClick={onClose} disabled={saving} className="h-11 rounded-q-control border border-q-border px-4 text-q-caption font-bold text-q-text-2">إلغاء</button><button disabled={saving || disabled} className={`h-11 rounded-q-control px-5 text-q-caption font-black text-q-on-primary disabled:cursor-not-allowed disabled:opacity-60 ${danger ? "bg-q-danger text-q-on-danger" : "bg-q-primary text-q-on-primary"}`}>{saving ? "جارٍ التنفيذ..." : label}</button></footer>; }
