"use client";
import Link from "next/link";
import { ArrowRight, RefreshCw } from "lucide-react";
import { Badge } from "@/shared/ui/badge";
import { Button } from "@/shared/ui/button";
import { Card } from "@/shared/ui/card";
import { JourneyRail, type JourneyStep } from "@/shared/ui/journey-rail";
import { PageHeader } from "@/shared/ui/page-header";
import type { MeetingDetail, MeetingMinutes } from "../model/meeting";

type Props = {
  meeting: MeetingDetail;
  minutes: MeetingMinutes | null;
  lastUpdatedAt: Date | null;
  refreshing: boolean;
  onRefresh: () => void;
};

const DAY = new Intl.DateTimeFormat("ar-SA-u-ca-gregory-nu-latn", { weekday: "long", day: "numeric", month: "long", year: "numeric", timeZone: "Asia/Riyadh" });
const TIME = new Intl.DateTimeFormat("ar-SA-u-nu-latn", { hour: "2-digit", minute: "2-digit", second: "2-digit" });

function formatDay(value?: string | null) {
  if (!value) return null;
  const date = new Date(/^\d{4}-\d{2}-\d{2}$/.test(value) ? `${value}T12:00:00Z` : value);
  return Number.isNaN(date.getTime()) ? null : DAY.format(date);
}

/** The minutes page title: the meeting named once, its place in the minutes route, and a quiet live-refresh note. */
export function MinutesPageHeader({ meeting, minutes, lastUpdatedAt, refreshing, onRefresh }: Props) {
  const completed = ["closed", "archived"].includes(meeting.status);
  const signing = meeting.status === "waiting_for_approval";
  const approvals = minutes?.approvals ?? [];
  const signed = approvals.filter((approval) => approval.approval_status === "approved").length;
  const byChair = minutes?.approval_basis === "chair_before_all_signatures";

  const status = completed
    ? <Badge tone="success">محضر معتمد</Badge>
    : signing ? <Badge tone="warning">بانتظار توقيعات الحاضرين</Badge>
    : <Badge tone="info">قيد إعداد المحضر</Badge>;

  const steps: JourneyStep[] = [
    { label: "إعداد المسودة", state: signing || completed ? "done" : "current", detail: signing || completed ? "ثُبّتت النسخة النهائية" : "يحرّرها مقرر المجلس" },
    {
      label: "توقيعات الحاضرين",
      state: completed ? "done" : signing ? "current" : "upcoming",
      detail: approvals.length ? `وقّع ${signed} من ${approvals.length}` : "بعد تثبيت النسخة",
    },
    {
      label: "اعتماد المحضر",
      state: completed ? "done" : "upcoming",
      detail: completed ? `${byChair ? "باعتماد رئيس المجلس" : "باكتمال التوقيعات"}${formatDay(minutes?.approved_at) ? ` · ${formatDay(minutes?.approved_at)}` : ""}` : "باكتمال التوقيعات أو باعتماد الرئيس",
    },
  ];

  const facts = [meeting.meeting_no, meeting.governance_unit_name_ar ?? meeting.unit_name_ar, formatDay(meeting.scheduled_date)].filter(Boolean).join(" · ");

  return <div className="space-y-4">
    <PageHeader
      title={meeting.title_ar}
      description={facts || "محضر الاجتماع"}
      meta={<div className="flex flex-wrap items-center gap-x-4 gap-y-2">
        {status}
        {!completed && <span className="inline-flex items-center gap-2 text-q-caption text-q-text-2">
          <span aria-hidden="true" className="h-2 w-2 rounded-full bg-q-success" />
          <span className="tabular-nums">يُحدَّث تلقائياً{lastUpdatedAt ? ` · آخر تحديث ${TIME.format(lastUpdatedAt)}` : ""}</span>
          <Button variant="ghost" type="button" onClick={onRefresh} disabled={refreshing} aria-label="تحديث الآن" title="تحديث الآن" className="min-h-11 w-11 px-0">
            <RefreshCw size={15} className={refreshing ? "animate-spin" : ""} />
          </Button>
        </span>}
      </div>}
      actions={<Link href="/admin/meetings" className="inline-flex min-h-11 items-center gap-2 rounded-q-control border border-q-border bg-q-surface px-4 text-q-ui font-bold text-q-link transition-colors hover:border-q-primary hover:bg-q-surface-2">
        <ArrowRight size={16} />الاجتماعات
      </Link>}
    />
    <Card className="rounded-q-card border border-q-border bg-q-surface px-3 py-4 sm:px-6">
      <JourneyRail label="مسار المحضر" steps={steps} />
    </Card>
  </div>;
}
