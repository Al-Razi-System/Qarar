"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { CalendarDays, Crown, UsersRound } from "lucide-react";
import { Button } from "@/shared/ui/button";
import { Dialog } from "@/shared/ui/dialog";
import { InlineMessage } from "@/shared/ui/inline-message";
import type { CouncilMembership } from "../model/types";

type MemberProfile = {
  id: string; email: string; full_name_ar: string; full_name_en?: string | null;
  employee_no?: string | null; mobile?: string | null; job_title?: string | null;
  status: "active" | "inactive" | "suspended";
  memberships?: { membership_id: string; role_name_ar: string; governance_unit_id: string; governance_unit_name_ar: string; membership_status: string; start_date: string; end_date?: string | null }[];
};

const statusLabels: Record<MemberProfile["status"], string> = { active: "نشط", inactive: "غير نشط", suspended: "معلّق" };
const dateFormat = new Intl.DateTimeFormat("ar-SA-u-ca-gregory-nu-latn", { year: "numeric", month: "short", day: "numeric" });
const formatDate = (value: string) => dateFormat.format(new Date(`${value}T00:00:00`));
const today = () => new Date().toISOString().slice(0, 10);

/** Who a council member is: their contact details and every role they hold, opened from the member card. */
export function CouncilMemberProfileDialog({ councilId, memberships, canManageRoles = false, onClose }: { councilId: string; memberships: CouncilMembership[]; canManageRoles?: boolean; onClose: () => void }) {
  const person = memberships[0];
  const [profile, setProfile] = useState<MemberProfile | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);

  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let live = true;
    fetchProfile(person.user_id)
      .then((value) => { if (live) { setProfile(value); setError(null); } })
      .catch((cause) => { if (live) setError(cause instanceof Error && /[\u0600-\u06ff]/.test(cause.message) ? cause.message : "تعذر تحميل بيانات العضو."); })
      .finally(() => { if (live) setLoading(false); });
    return () => { live = false; };
  }, [person.user_id, attempt]);
  const retry = () => { setLoading(true); setError(null); setAttempt((value) => value + 1); };

  const now = today();
  const elsewhere = (profile?.memberships ?? []).filter((item) => item.governance_unit_id !== councilId && item.membership_status === "active"
    && item.start_date <= now && (!item.end_date || item.end_date >= now));

  return <Dialog title={person.full_name_ar} description={profile?.full_name_en || undefined} onClose={onClose} size="lg" scrollContent
    footer={canManageRoles ? <Link href={`/admin/users/${person.user_id}/roles`} className="text-q-ui font-bold text-q-link underline">إدارة أدوار العضو</Link> : undefined}>
    <section aria-label="بيانات العضو">
      {loading && <p role="status" className="m-0 text-q-caption text-q-text-2">جارٍ تحميل بيانات العضو…</p>}
      {error && <InlineMessage tone="error"><span className="flex flex-wrap items-center justify-between gap-2">{error}<Button variant="secondary" onClick={retry}>إعادة المحاولة</Button></span></InlineMessage>}
      {profile && <dl className="m-0 grid gap-3 sm:grid-cols-2">
        <Field label="البريد الإلكتروني" value={profile.email} ltr />
        <Field label="الجوال" value={profile.mobile} ltr />
        <Field label="المسمى الوظيفي" value={profile.job_title} />
        <Field label="الرقم الوظيفي" value={profile.employee_no} ltr />
        <Field label="حالة الحساب" value={statusLabels[profile.status] ?? "غير معروفة"} />
      </dl>}
    </section>
    <section aria-label="أدواره في هذا المجلس">
      <h3 className="m-0 mb-2 text-q-ui font-bold text-q-text-2">أدواره في هذا المجلس</h3>
      <ul className="m-0 grid list-none gap-2 p-0">{memberships.map((membership) => <li key={membership.id} className="flex flex-wrap items-center gap-2 rounded-q-control border border-q-border bg-q-surface-2 p-3 text-q-caption">
        {membership.role_code === "council_chair" || membership.role_code === "council_rapporteur" ? <Crown size={13} aria-hidden="true" /> : <UsersRound size={13} aria-hidden="true" />}
        <strong className="text-q-text">{membership.membership_title || membership.role_name_ar}</strong>
        <span className="text-q-text-2">{membership.is_effective ? "فعال" : "منتهٍ"}</span>
        <span className="ms-auto flex items-center gap-1 text-q-text-2"><CalendarDays size={11} aria-hidden="true" />{formatDate(membership.start_date)} ← {membership.end_date ? formatDate(membership.end_date) : "مستمرة"}</span>
      </li>)}</ul>
    </section>
    {profile && <section aria-label="عضويات أخرى">
      <h3 className="m-0 mb-2 text-q-ui font-bold text-q-text-2">عضويات فعالة في مجالس أخرى</h3>
      {elsewhere.length ? <ul className="m-0 grid list-none gap-1 p-0 text-q-caption">{elsewhere.map((item) => <li key={item.membership_id}><strong>{item.governance_unit_name_ar}</strong> · {item.role_name_ar}</li>)}</ul>
        : <p className="m-0 text-q-caption text-q-text-2">لا توجد.</p>}
    </section>}
  </Dialog>;
}

async function fetchProfile(userId: string): Promise<MemberProfile> {
  const response = await fetch(`/api/admin/users/${encodeURIComponent(userId)}`, { cache: "no-store" });
  const body = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(typeof body.message === "string" ? body.message : "تعذر تحميل بيانات العضو.");
  return body as MemberProfile;
}

function Field({ label, value, ltr = false }: { label: string; value?: string | null; ltr?: boolean }) {
  return <div className="rounded-q-control border border-q-border bg-q-bg p-3">
    <dt className="text-q-caption font-bold text-q-text-2">{label}</dt>
    <dd className="m-0 mt-1 text-right text-q-ui font-bold text-q-text" dir={value && ltr ? "ltr" : undefined}>{value || "غير مسجل"}</dd>
  </div>;
}
