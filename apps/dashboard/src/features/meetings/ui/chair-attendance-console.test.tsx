import { cleanup, render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Attendance, LiveMeetingSession } from "../model/live-meeting";
import { ChairAttendanceConsole } from "./chair-attendance-console";

afterEach(cleanup);

const person = (n: number, over: Partial<Attendance> = {}): Attendance => ({ id: `r${n}`, user_id: `u${n}`, full_name_ar: `عضو ${n}`, status: "pending", verification_status: "unclaimed", updated_at: `t${n}`, ...over });
const sessionOf = (attendance: Attendance[], viewer: Partial<LiveMeetingSession["viewer"]> = {}, locked = false) => ({
  viewer: { user_id: "u1", mode: "chair", can_verify_attendance: true, can_lock_attendance: true, ...viewer },
  meeting: { id: "m", title_ar: "اجتماع", status: "in_progress", updated_at: "t", attendance_locked: locked },
  attendance, my_attendance: null, quorum: { present_members: 0, eligible_members: attendance.length }, open_voting_rounds: [],
}) as unknown as LiveMeetingSession;

function setup(session: LiveMeetingSession, over: Record<string, unknown> = {}) {
  const onSave = vi.fn(async () => true);
  const props = { session, busy: false, canLock: true, onOpenQr: vi.fn(), onRefreshQuorum: vi.fn(), onSave, ...over };
  return { onSave: props.onSave as typeof onSave, props, view: render(<ChairAttendanceConsole {...props} />) };
}
const three = [person(1), person(2), person(3)];
const choice = (n: number, name: string) => within(screen.getByRole("radiogroup", { name: `حالة عضو ${n}` })).getByRole("radio", { name });

describe("ChairAttendanceConsole", () => {
  it("starts everyone as present, the chair included, and records nobody until it is saved", async () => {
    const { onSave } = setup(sessionOf(three));
    for (const n of [1, 2, 3]) expect(choice(n, "حاضر")).toHaveAttribute("aria-checked", "true");
    expect(choice(1, "غائب")).toBeEnabled();
    expect(screen.getAllByText("لم يُحفظ")).toHaveLength(3);
    expect(onSave).not.toHaveBeenCalled();
    await userEvent.click(choice(2, "غائب"));
    await userEvent.click(screen.getByRole("button", { name: "حفظ الحضور (3)" }));
    expect(onSave).toHaveBeenCalledWith([
      { attendance_record_id: "r1", status: "present", expected_updated_at: "t1" },
      { attendance_record_id: "r2", status: "absent", expected_updated_at: "t2" },
      { attendance_record_id: "r3", status: "present", expected_updated_at: "t3" },
    ], false);
  });

  it("marks several members in one click", async () => {
    setup(sessionOf(three));
    await userEvent.click(screen.getByRole("checkbox", { name: "تحديد عضو 2" }));
    await userEvent.click(screen.getByRole("checkbox", { name: "تحديد عضو 3" }));
    await userEvent.click(screen.getByRole("button", { name: "جعل المحددين: معتذر" }));
    expect(screen.getByText("1 حاضر · 2 معتذر · 0 غائب")).toBeVisible();
    await userEvent.click(screen.getByRole("checkbox", { name: "تحديد الكل" }));
    await userEvent.click(screen.getByRole("button", { name: "جعل المحددين: غائب" }));
    expect(screen.getByText("0 حاضر · 0 معتذر · 3 غائب")).toBeVisible();
  });

  it("sends only what differs from the saved roster", async () => {
    const { onSave } = setup(sessionOf([person(1, { status: "present", verification_status: "verified" }), person(2, { status: "absent", verification_status: "rejected" })]));
    expect(screen.getByRole("button", { name: "الحضور محفوظ" })).toBeDisabled();
    await userEvent.click(choice(2, "حاضر"));
    await userEvent.click(screen.getByRole("button", { name: "حفظ الحضور (1)" }));
    expect(onSave).toHaveBeenCalledWith([{ attendance_record_id: "r2", status: "present", expected_updated_at: "t2" }], false);
  });

  it("saves and locks together, only after a confirmation that states the counts", async () => {
    const { onSave } = setup(sessionOf(three));
    await userEvent.click(choice(3, "غائب"));
    await userEvent.click(screen.getByRole("button", { name: "حفظ وتثبيت الحضور" }));
    const dialog = screen.getByRole("dialog");
    expect(dialog).toHaveTextContent("2 حاضر، 0 معتذر، 1 غائب");
    expect(onSave).not.toHaveBeenCalled();
    await userEvent.click(within(dialog).getByRole("button", { name: "تثبيت الحضور" }));
    expect(onSave).toHaveBeenCalledWith(expect.arrayContaining([expect.objectContaining({ attendance_record_id: "r3", status: "absent" })]), true);
  });

  it("keeps the choices and shows the reason when the save is refused", async () => {
    setup(sessionOf(three), { onSave: vi.fn(async () => false), error: "تغيّر سجل الحضور من شاشة أخرى." });
    expect(screen.queryByText("تغيّر سجل الحضور من شاشة أخرى.")).not.toBeInTheDocument();
    await userEvent.click(choice(2, "غائب"));
    await userEvent.click(screen.getByRole("button", { name: "حفظ الحضور (3)" }));
    expect(await screen.findByText("تغيّر سجل الحضور من شاشة أخرى.")).toBeVisible();
    expect(choice(2, "غائب")).toHaveAttribute("aria-checked", "true");
  });

  it("drops a choice once another screen changed that member", async () => {
    const { props, view } = setup(sessionOf(three));
    await userEvent.click(choice(2, "غائب"));
    view.rerender(<ChairAttendanceConsole {...props} session={sessionOf([person(1), person(2, { status: "excused", verification_status: "verified", updated_at: "newer" }), person(3)])} />);
    expect(choice(2, "معتذر")).toHaveAttribute("aria-checked", "true");
  });

  it("does not let an attendance officer who is not a leader record themself", () => {
    setup(sessionOf(three, { mode: "member" }));
    expect(choice(1, "حاضر")).toBeDisabled();
    expect(choice(2, "حاضر")).toBeEnabled();
    expect(screen.getByRole("button", { name: "حفظ وتثبيت الحضور" })).toBeDisabled();
    expect(screen.getByText("يُثبَّت الحضور بعد أن يعتمد رئيس المجلس أو مقرره حضورك.")).toBeVisible();
  });

  it("changes nothing once the roster is locked", () => {
    setup(sessionOf([person(1, { status: "present", verification_status: "verified" })], {}, true));
    expect(choice(1, "غائب")).toBeDisabled();
    expect(screen.queryByRole("button", { name: /حفظ/ })).not.toBeInTheDocument();
    expect(screen.getByText("تم تثبيت الحضور")).toBeVisible();
  });
});
