import type { Attendance, LiveMeetingSession } from "./live-meeting";

/** What a member may be recorded as. */
export type AttendanceChoice = "present" | "excused" | "absent";

/**
 * A choice made on this screen and not saved yet. It answers one version of the
 * record: once another screen or the member's own check-in changes the record,
 * the choice no longer applies.
 */
export type AttendanceDraft = { status: AttendanceChoice; basedOn: string };
export type AttendanceDrafts = Record<string, AttendanceDraft>;
export type AttendanceEntry = { attendance_record_id: string; status: AttendanceChoice; expected_updated_at: string };

export const isResolved = (record: Attendance) => record.verification_status === "verified" || record.verification_status === "rejected";

function draftOf(record: Attendance, drafts: AttendanceDrafts) {
  const draft = drafts[record.id];
  return draft && draft.basedOn === record.updated_at ? draft : undefined;
}

/** What the screen shows for a member: the choice made here, what is saved, or «present» until someone says otherwise. */
export function shownStatus(record: Attendance, drafts: AttendanceDrafts): string {
  return draftOf(record, drafts)?.status ?? (isResolved(record) ? record.status : "present");
}

/** A member whose shown status is not what the server holds. */
export const isUnsaved = (record: Attendance, drafts: AttendanceDrafts) => !isResolved(record) || shownStatus(record, drafts) !== record.status;

/** The chair and the rapporteur record their own attendance; nobody else does. */
export function mayRecord(record: Attendance, viewer: LiveMeetingSession["viewer"]) {
  return viewer.can_verify_attendance && (record.user_id !== viewer.user_id || viewer.mode !== "member");
}

/** The members to send to the server, each with the version of the record this screen saw. */
export function attendanceEntries(records: Attendance[], drafts: AttendanceDrafts, viewer: LiveMeetingSession["viewer"]): AttendanceEntry[] {
  return records
    .filter((record) => mayRecord(record, viewer) && isUnsaved(record, drafts))
    .map((record) => ({ attendance_record_id: record.id, status: shownStatus(record, drafts) as AttendanceChoice, expected_updated_at: record.updated_at }));
}

export function countByStatus(records: Attendance[], drafts: AttendanceDrafts) {
  const counts = { present: 0, excused: 0, absent: 0 };
  for (const record of records) {
    const status = shownStatus(record, drafts);
    if (status === "excused" || status === "absent") counts[status] += 1;
    else counts.present += 1;
  }
  return counts;
}
