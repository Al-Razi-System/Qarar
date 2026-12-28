"use client";

import { useState } from "react";
import { Badge } from "@/shared/ui/badge";
import { Button } from "@/shared/ui/button";
import { Card } from "@/shared/ui/card";
import { useConfirm } from "@/shared/ui/confirm-dialog";
import { InlineMessage } from "@/shared/ui/inline-message";
import { SegmentedControl } from "@/shared/ui/segmented-control";
import { cn } from "@/shared/lib/utils";
import type { Attendance, LiveMeetingSession } from "../model/live-meeting";
import { attendanceEntries, countByStatus, isResolved, isUnsaved, mayRecord, shownStatus, type AttendanceChoice, type AttendanceDrafts, type AttendanceEntry } from "../model/attendance-roster";

const choices: ReadonlyArray<{ value: AttendanceChoice; label: string }> = [
  { value: "present", label: "حاضر" },
  { value: "excused", label: "معتذر" },
  { value: "absent", label: "غائب" },
];

/**
 * The council's roster. Everyone starts as «present» on this screen; whoever
 * runs the meeting changes the absent and the excused, one by one or many at
 * once, and saves the whole list in one call. Nothing is recorded, and the
 * quorum does not count anyone, before that.
 */
export function ChairAttendanceConsole({ session, busy, canLock, error, onOpenQr, onRefreshQuorum, onSave }: {
  session: LiveMeetingSession;
  busy: boolean;
  canLock: boolean;
  /** Why the last action failed; shown beside the buttons after a refused save. */
  error?: string | null;
  onOpenQr: () => void;
  onRefreshQuorum: () => void;
  /** Saves the list, and locks the roster with it when asked. Resolves to whether it was saved. */
  onSave: (entries: AttendanceEntry[], lock: boolean) => Promise<boolean>;
}) {
  const [drafts, setDrafts] = useState<AttendanceDrafts>({});
  const [selected, setSelected] = useState<ReadonlySet<string>>(new Set());
  const [failed, setFailed] = useState(false);
  const [confirm, confirmDialog] = useConfirm();

  const { viewer, attendance } = session;
  const locked = session.meeting.attendance_locked;
  const editable = attendance.filter((record) => !locked && mayRecord(record, viewer));
  const picked = editable.filter((record) => selected.has(record.id));
  const entries = locked ? [] : attendanceEntries(attendance, drafts, viewer);
  const counts = countByStatus(attendance, drafts);
  const claims = attendance.filter((record) => record.verification_status === "pending_verification").length;
  const unresolved = attendance.filter((record) => !isResolved(record)).length;
  // Someone this viewer may not record (only their own name, when they are not a leader) still has to be recorded by another.
  const outOfReach = attendance.some((record) => !isResolved(record) && !mayRecord(record, viewer));

  function choose(records: Attendance[], status: AttendanceChoice) {
    setFailed(false);
    setDrafts((current) => ({ ...current, ...Object.fromEntries(records.map((record) => [record.id, { status, basedOn: record.updated_at }])) }));
  }

  function toggle(id: string) {
    setSelected((current) => {
      const next = new Set(current);
      if (!next.delete(id)) next.add(id);
      return next;
    });
  }

  async function save(lock: boolean) {
    if (lock && !(await confirm(
      `يُثبَّت الحضور: ${counts.present} حاضر، ${counts.excused} معتذر، ${counts.absent} غائب. بعد التثبيت لا يتغير السجل، ويُغلق رمز الحضور، ويُعتمد النصاب للتصويت.`,
      { confirmLabel: "تثبيت الحضور" },
    ))) return;
    setFailed(false);
    const saved = await onSave(entries, lock);
    setFailed(!saved);
    // After a refusal the choices stay, so nobody has to mark the list again.
    if (saved) { setDrafts({}); setSelected(new Set()); }
  }

  return (
    <div className="flex flex-col gap-4 font-sans text-q-text">
      <dl className="m-0 grid grid-cols-3 gap-2 sm:gap-3">
        <Metric label="حاضر معتمد" value={session.quorum?.present_members ?? 0} />
        <Metric label="سجّلوا بالرمز" value={claims} />
        <Metric label="إجمالي المدعوين" value={session.quorum?.eligible_members ?? attendance.length} />
      </dl>
      <Card className="flex flex-col gap-5">
        <header className="flex flex-wrap items-center justify-between gap-4">
          <div className="min-w-0">
            <div className="flex flex-wrap items-center gap-2">
              <h2 className="m-0 text-q-h3 font-bold">تحضير الأعضاء</h2>
              {session.checkin_session?.status === "active" && <Badge tone="success">رمز الحضور مفتوح</Badge>}
              {locked && <Badge tone="neutral">السجل مثبّت</Badge>}
            </div>
            {!locked && <p className="m-0 mt-1 text-q-caption text-q-text-2">الجميع محدد «حاضر» مبدئياً. غيّر الغائب والمعتذر، ثم احفظ. لا يُحسب أحد في النصاب قبل الحفظ.</p>}
          </div>
          <div className="flex flex-col items-start gap-1">
            <div className="flex flex-wrap gap-2">
              <Button variant="secondary" onClick={onRefreshQuorum} disabled={busy}>تحديث النصاب</Button>
              <Button variant="secondary" onClick={onOpenQr} disabled={busy || locked}>عرض رمز QR</Button>
            </div>
            {locked && <span className="text-q-caption text-q-text-2">ثُبّت سجل الحضور، فلا يُصدر رمز جديد.</span>}
          </div>
        </header>

        {editable.length > 0 && (
          <section aria-label="تحديد عدة أعضاء" className="flex flex-wrap items-center gap-x-4 gap-y-2 rounded-q-card bg-q-surface-2 px-3 py-2">
            <label className="flex min-h-11 cursor-pointer items-center gap-3 text-q-ui font-bold">
              <input
                type="checkbox"
                className="h-5 w-5 accent-q-primary"
                checked={picked.length === editable.length}
                ref={(input) => { if (input) input.indeterminate = picked.length > 0 && picked.length < editable.length; }}
                disabled={busy}
                onChange={() => setSelected(picked.length === editable.length ? new Set() : new Set(editable.map((record) => record.id)))}
              />
              تحديد الكل
            </label>
            <span className="text-q-caption text-q-text-2" aria-live="polite">{picked.length ? `المحدد ${picked.length}، اجعلهم:` : "حدّد أكثر من عضو لتغيير حالتهم معاً."}</span>
            {picked.length > 0 && (
              <div className="flex flex-wrap gap-2">
                {choices.map((choice) => (
                  <Button key={choice.value} variant="secondary" disabled={busy} aria-label={`جعل المحددين: ${choice.label}`} onClick={() => { choose(picked, choice.value); setSelected(new Set()); }}>{choice.label}</Button>
                ))}
              </div>
            )}
          </section>
        )}

        <ul aria-label="سجل أعضاء الاجتماع" className="m-0 grid list-none gap-2 p-0 lg:grid-cols-2">
          {attendance.map((record) => {
            const own = record.user_id === viewer.user_id;
            const allowed = !locked && mayRecord(record, viewer);
            const status = shownStatus(record, drafts);
            const unsaved = !locked && isUnsaved(record, drafts);
            return (
              <li key={record.id} className={cn("@container rounded-q-card border bg-q-surface p-3", selected.has(record.id) && allowed ? "border-q-primary" : "border-q-border")}>
                <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
                  <label className={cn("flex min-h-11 min-w-0 flex-1 basis-full items-center gap-3 @md:basis-0", allowed && "cursor-pointer")}>
                    {!locked && <input type="checkbox" className="h-5 w-5 shrink-0 accent-q-primary" aria-label={`تحديد ${record.full_name_ar}`} checked={selected.has(record.id) && allowed} disabled={busy || !allowed} onChange={() => toggle(record.id)} />}
                    <span className="min-w-0">
                      <span className="block break-words text-q-ui font-bold">{record.full_name_ar}</span>
                      <span className="mt-1 flex flex-wrap items-center gap-1.5">
                        {own && <Badge tone="info">أنت</Badge>}
                        {record.verification_status === "pending_verification" && <Badge tone="info">سجّل بالرمز</Badge>}
                        {unsaved ? <Badge tone="warning">لم يُحفظ</Badge> : <Badge tone="neutral">{locked ? "مثبّت" : "محفوظ"}</Badge>}
                        {!locked && !allowed && <span className="text-q-caption text-q-text-2">يعتمد حضورك رئيس المجلس أو مقرره.</span>}
                      </span>
                    </span>
                  </label>
                  <SegmentedControl
                    label={`حالة ${record.full_name_ar}`}
                    options={choices}
                    value={status as AttendanceChoice}
                    disabled={busy || !allowed}
                    onChange={(next) => choose([record], next)}
                    className="w-full @md:w-auto"
                  />
                </div>
              </li>
            );
          })}
        </ul>

        <footer className="flex flex-col gap-3 border-t border-q-border pt-4">
          {failed && error && <InlineMessage tone="error">{error}</InlineMessage>}
          <div className="flex flex-wrap items-center justify-between gap-3">
            <p className="m-0 text-q-ui font-bold tabular-nums">{counts.present} حاضر · {counts.excused} معتذر · {counts.absent} غائب</p>
            {locked ? <Badge tone="success">تم تثبيت الحضور</Badge> : (
              <div className="flex flex-wrap gap-2">
                <Button variant="secondary" onClick={() => void save(false)} disabled={busy || entries.length === 0}>{entries.length ? `حفظ الحضور (${entries.length})` : "الحضور محفوظ"}</Button>
                {canLock && <Button onClick={() => void save(true)} disabled={busy || outOfReach}>{entries.length ? "حفظ وتثبيت الحضور" : "تثبيت الحضور"}</Button>}
              </div>
            )}
          </div>
          {!locked && canLock && outOfReach && <p className="m-0 text-q-caption text-q-text-2">يُثبَّت الحضور بعد أن يعتمد رئيس المجلس أو مقرره حضورك.</p>}
          {!locked && !canLock && <p className="m-0 text-q-caption text-q-text-2">{unresolved ? `بقي ${unresolved} دون حفظ. ` : ""}يثبّت رئيس المجلس أو مقرره السجل بعد حفظه.</p>}
        </footer>
      </Card>
      {confirmDialog}
    </div>
  );
}

function Metric({ label, value }: { label: string; value: number }) {
  return (
    <div className="rounded-q-card border border-q-border bg-q-surface p-4">
      <dd className="m-0 text-q-h2 font-bold tabular-nums">{value}</dd>
      <dt className="text-q-caption font-bold text-q-text-2">{label}</dt>
    </div>
  );
}
