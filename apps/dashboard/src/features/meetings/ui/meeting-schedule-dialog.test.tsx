import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, expect, it, vi } from "vitest";

const rpc = vi.hoisted(() => vi.fn());
vi.mock("../api/meetings-client", async (importOriginal) => ({ ...(await importOriginal<typeof import("../api/meetings-client")>()), meetingRpc: rpc }));
import { MeetingApiError } from "../api/meetings-client";
import { MeetingScheduleDialog } from "./meeting-schedule-dialog";

const planned = {
  id: "m1", title_ar: "اجتماع مجلس الكلية", status: "draft", scheduled_date: "2026-10-08", start_time: null, end_time: null,
  planned_window_start: "2026-10-08", planned_window_end: "2026-10-14", schedule_date_confirmed: false,
  location_type: "onsite", location_details: "الكبرى", updated_at: "2026-10-01T00:00:00Z", quorum_percentage: 60, meeting_type_id: "t1",
};

beforeEach(() => rpc.mockReset());

function fill(date: string, start: string, end: string) {
  fireEvent.change(screen.getByLabelText("تاريخ الانعقاد"), { target: { value: date } });
  fireEvent.change(screen.getByLabelText("وقت البداية"), { target: { value: start } });
  fireEvent.change(screen.getByLabelText("وقت النهاية"), { target: { value: end } });
}

it("asks only for the session's time and place", () => {
  render(<MeetingScheduleDialog meeting={planned as never} onClose={vi.fn()} onSaved={vi.fn()}/>);
  expect(screen.getByRole("dialog", { name: "موعد الجلسة ومكانها" })).toBeVisible();
  expect(screen.queryByLabelText(/النصاب/)).not.toBeInTheDocument();
  expect(screen.queryByLabelText(/نوع الاجتماع/)).not.toBeInTheDocument();
  expect(screen.queryByLabelText(/اسم الاجتماع/)).not.toBeInTheDocument();
  expect(screen.getByText(/أسبوع الدورة المخطط: 8 – 14 أكتوبر/)).toBeVisible();
});

it("refuses an end that is not after the start before sending anything", async () => {
  render(<MeetingScheduleDialog meeting={planned as never} onClose={vi.fn()} onSaved={vi.fn()}/>);
  fill("2026-10-12", "12:59", "12:59");
  fireEvent.click(screen.getByRole("button", { name: "حفظ الموعد والمكان" }));
  expect(await screen.findByText(/يجب أن يكون وقت النهاية بعد وقت البداية/)).toBeVisible();
  expect(rpc).not.toHaveBeenCalled();
});

it("allows a day outside the planned week once a reason is written, and sends that reason", async () => {
  const onSaved = vi.fn();
  rpc.mockResolvedValue({ ...planned, scheduled_date: "2026-10-20" });
  render(<MeetingScheduleDialog meeting={planned as never} onClose={vi.fn()} onSaved={onSaved}/>);
  fill("2026-10-20", "10:00", "12:00");
  expect(screen.getByText(/هذا اليوم خارج أسبوع الدورة المخطط/)).toBeVisible();
  fireEvent.click(screen.getByRole("button", { name: "حفظ الموعد والمكان" }));
  expect(await screen.findByText("اكتب سبب الانعقاد خارج أسبوع الدورة (5 أحرف على الأقل).")).toBeVisible();
  expect(rpc).not.toHaveBeenCalled();
  fireEvent.change(screen.getByLabelText("سبب الانعقاد خارج أسبوع الدورة"), { target: { value: "سفر رئيس المجلس" } });
  fireEvent.click(screen.getByRole("button", { name: "حفظ الموعد والمكان" }));
  await waitFor(() => expect(rpc).toHaveBeenCalledWith("reschedule_meeting_session_v2", {
    p_meeting_id: "m1", p_scheduled_date: "2026-10-20", p_start_time: "10:00", p_end_time: "12:00",
    p_location_type: "onsite", p_location_details: "الكبرى", p_off_plan_reason: "سفر رئيس المجلس", p_expected_updated_at: "2026-10-01T00:00:00Z",
  }));
  expect(onSaved).toHaveBeenCalled();
});

it("needs no reason inside the planned week and keeps a server refusal in place", async () => {
  rpc.mockRejectedValueOnce(new Error("عدّل شخص آخر هذا الاجتماع للتو. حدّث الصفحة ثم أعد المحاولة."));
  render(<MeetingScheduleDialog meeting={planned as never} onClose={vi.fn()} onSaved={vi.fn()}/>);
  fill("2026-10-12", "10:00", "12:00");
  expect(screen.queryByLabelText("سبب الانعقاد خارج أسبوع الدورة")).not.toBeInTheDocument();
  fireEvent.click(screen.getByRole("button", { name: "حفظ الموعد والمكان" }));
  expect(await screen.findByText("عدّل شخص آخر هذا الاجتماع للتو. حدّث الصفحة ثم أعد المحاولة.")).toBeVisible();
  expect(rpc).toHaveBeenCalledWith("reschedule_meeting_session_v2", expect.objectContaining({ p_off_plan_reason: null }));
  expect(screen.getByLabelText("تاريخ الانعقاد")).toHaveValue("2026-10-12");
});

it("refuses a day inside the next cycle before sending anything", async () => {
  render(<MeetingScheduleDialog meeting={{ ...planned, next_cycle_start: "2026-11-08" } as never} onClose={vi.fn()} onSaved={vi.fn()}/>);
  expect(screen.getByText(/آخر يوم يمكن الانعقاد فيه: السبت، 7 نوفمبر 2026/)).toBeVisible();
  fill("2026-11-09", "10:00", "12:00");
  fireEvent.change(screen.getByLabelText("سبب الانعقاد خارج أسبوع الدورة"), { target: { value: "تأخر بسبب السفر" } });
  fireEvent.click(screen.getByRole("button", { name: "حفظ الموعد والمكان" }));
  expect(await screen.findByText("يقع هذا اليوم في دورة الاجتماع التالية؛ اختر يومًا حتى السبت، 7 نوفمبر 2026.")).toBeVisible();
  expect(rpc).not.toHaveBeenCalled();
});

it("takes the meeting's current version on a conflict and keeps what the chair typed", async () => {
  rpc.mockImplementation(async (contract: string, params: Record<string, unknown>) => {
    if (contract === "reschedule_meeting_session_v2" && params.p_expected_updated_at === "2026-10-01T00:00:00Z") {
      throw new MeetingApiError("عدّل شخص آخر هذا الاجتماع للتو. حدّث الصفحة ثم أعد المحاولة.", 409, "PT409");
    }
    if (contract === "get_meeting_detail") return { ...planned, updated_at: "2026-10-02T09:00:00Z" };
    return { ...planned, scheduled_date: "2026-10-09" };
  });
  const onSaved = vi.fn();
  render(<MeetingScheduleDialog meeting={planned as never} onClose={vi.fn()} onSaved={onSaved}/>);
  fill("2026-10-09", "16:00", "18:00");
  fireEvent.click(screen.getByRole("button", { name: "حفظ الموعد والمكان" }));
  expect(await screen.findByText(/تغيّر الاجتماع بعد فتح هذه النافذة/)).toBeVisible();
  expect(screen.getByLabelText("تاريخ الانعقاد")).toHaveValue("2026-10-09");
  expect(onSaved).not.toHaveBeenCalled();
  fireEvent.click(screen.getByRole("button", { name: "حفظ الموعد والمكان" }));
  await waitFor(() => expect(onSaved).toHaveBeenCalled());
  expect(rpc).toHaveBeenLastCalledWith("reschedule_meeting_session_v2", expect.objectContaining({ p_expected_updated_at: "2026-10-02T09:00:00Z" }));
});

it("explains a midnight end typed for noon and fixes it in one click", async () => {
  rpc.mockResolvedValue({ ...planned, scheduled_date: "2026-10-12" });
  render(<MeetingScheduleDialog meeting={planned as never} onClose={vi.fn()} onSaved={vi.fn()}/>);
  fill("2026-10-12", "10:00", "00:00");
  expect(screen.getByText("12:00 منتصف الليل")).toBeVisible();
  fireEvent.click(screen.getByRole("button", { name: "حفظ الموعد والمكان" }));
  expect(await screen.findByText(/وقت النهاية 12:00 منتصف الليل قبل وقت البداية 10:00 صباحاً/)).toBeVisible();
  expect(rpc).not.toHaveBeenCalled();
  fireEvent.click(screen.getByRole("button", { name: "اجعلها 12:00 ظهراً" }));
  expect(screen.getByLabelText("وقت النهاية")).toHaveValue("12:00");
  expect(screen.getByText("12:00 ظهراً")).toBeVisible();
});
