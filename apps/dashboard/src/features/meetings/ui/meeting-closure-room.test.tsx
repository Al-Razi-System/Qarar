import { act, cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { MeetingClosureRoom } from "./meeting-closure-room";

const rpc = vi.hoisted(() => vi.fn());
vi.mock("../api/meetings-client", async (original) => ({ ...(await original<typeof import("../api/meetings-client")>()), meetingRpc: rpc }));
vi.mock("./minutes-page-header", () => ({ MinutesPageHeader: () => null }));
vi.mock("./meeting-minutes-workspace", () => ({
  MeetingMinutesWorkspace: ({ text, onTextChange, onSave, saveStatus }: { text: string; onTextChange: (v: string) => void; onSave: () => void; saveStatus: React.ReactNode }) =>
    <div><textarea aria-label="المحضر" value={text} onChange={(event) => onTextChange(event.target.value)} /><button onClick={onSave}>حفظ المسودة</button>{saveStatus}</div>,
}));

const { MeetingApiError } = await import("../api/meetings-client");
const SAVED = "نص المحضر المحفوظ على الخادم منذ الأمس";
const EDITED = "نص المحضر بعد تعديلات المجلس الكبيرة اليوم";
const KEY = "qarar:minutes-draft:m1";
let server: { content_draft: string; updated_at: string };
let saveFails: Error | null;

function backend(contract: string, params: Record<string, unknown>) {
  if (contract === "get_meeting_detail") return Promise.resolve({ id: "m1", status: "waiting_for_minutes" });
  if (contract === "get_meeting_minutes") return Promise.resolve({ id: "min1", status: "draft", viewer_can_edit: true, content_final: null, ...server });
  if (contract === "save_meeting_minutes_draft") {
    if (saveFails) return Promise.reject(saveFails);
    if (params.p_expected_updated_at !== server.updated_at) return Promise.reject(new MeetingApiError("تم تحديث المحضر؛ أعد تحميله.", 409, "PT409"));
    server = { content_draft: String(params.p_content), updated_at: `t${Number(server.updated_at.slice(1)) + 1}` };
    return Promise.resolve({ id: "min1", status: "draft", updated_at: server.updated_at });
  }
  return Promise.resolve(null);
}
const saves = () => rpc.mock.calls.filter(([contract]) => contract === "save_meeting_minutes_draft");
const settle = (ms = 0) => act(async () => { await vi.advanceTimersByTimeAsync(ms); });
async function open() { render(<MeetingClosureRoom meetingId="m1" />); await settle(); return screen.getByLabelText("المحضر") as HTMLTextAreaElement; }

describe("minutes draft autosave", () => {
  beforeEach(() => {
    vi.useFakeTimers(); window.localStorage.clear(); rpc.mockReset(); rpc.mockImplementation(backend);
    server = { content_draft: SAVED, updated_at: "t1" }; saveFails = null;
  });
  afterEach(() => { cleanup(); vi.useRealTimers(); });

  it("saves an edit to the server by itself shortly after typing stops", async () => {
    const editor = await open();
    fireEvent.change(editor, { target: { value: EDITED } });
    expect(saves()).toHaveLength(0);
    expect(JSON.parse(window.localStorage.getItem(KEY)!).text).toBe(EDITED);
    await settle(2_100);
    expect(saves()).toHaveLength(1);
    expect(server.content_draft).toBe(EDITED);
    expect(screen.getByText(/حُفظت التعديلات تلقائياً/)).toBeTruthy();
    expect(window.localStorage.getItem(KEY)).toBeNull();
  });

  it("chains consecutive autosaves on the version the previous one returned", async () => {
    const editor = await open();
    fireEvent.change(editor, { target: { value: EDITED } }); await settle(2_100);
    fireEvent.change(editor, { target: { value: `${EDITED} وإضافة` } }); await settle(2_100);
    expect(saves().map(([, params]) => params.p_expected_updated_at)).toEqual(["t1", "t2"]);
    expect(server.content_draft).toBe(`${EDITED} وإضافة`);
  });

  it("keeps the text on screen and on the device when the server is unreachable, then retries", async () => {
    const editor = await open();
    saveFails = new MeetingApiError("تعذر الوصول إلى خادم قرار.", 0, "NETWORK_UNREACHABLE");
    fireEvent.change(editor, { target: { value: EDITED } }); await settle(2_100);
    expect(screen.getByRole("alert").textContent).toContain("نصك محفوظ على هذا الجهاز");
    expect(editor.value).toBe(EDITED);
    expect(JSON.parse(window.localStorage.getItem(KEY)!).text).toBe(EDITED);
    saveFails = null; await settle(10_100);
    expect(server.content_draft).toBe(EDITED);
  });

  it("does not overwrite a copy changed elsewhere, and does not lose the local text", async () => {
    const editor = await open();
    server = { content_draft: "نص كتبه المقرر من جهاز آخر في الأثناء", updated_at: "t5" };
    fireEvent.change(editor, { target: { value: EDITED } }); await settle(2_100);
    expect(screen.getByText(/عُدّل المحضر المحفوظ من جهاز أو مستخدم آخر/)).toBeTruthy();
    expect(editor.value).toBe(EDITED);
    expect(server.content_draft).not.toBe(EDITED);
    fireEvent.click(screen.getByRole("button", { name: "احفظ نصي فوق النسخة المحفوظة" })); await settle();
    expect(server.content_draft).toBe(EDITED);
  });

  it("offers back edits left on the device by an earlier visit that never reached the server", async () => {
    window.localStorage.setItem(KEY, JSON.stringify({ text: EDITED, savedAt: "2026-12-13T10:00:00.000Z" }));
    const editor = await open();
    expect(editor.value).toBe(SAVED);
    fireEvent.click(screen.getByRole("button", { name: "استعادة تعديلاتي" }));
    expect(editor.value).toBe(EDITED);
    await settle(2_100);
    expect(server.content_draft).toBe(EDITED);
  });

  it("a poll that answers during typing never puts the old text back", async () => {
    const editor = await open();
    fireEvent.change(editor, { target: { value: EDITED } });
    await settle(1_000); act(() => { window.dispatchEvent(new Event("focus")); }); await settle();
    expect(editor.value).toBe(EDITED);
  });

  it("the save button still saves at once", async () => {
    const editor = await open();
    fireEvent.change(editor, { target: { value: EDITED } });
    fireEvent.click(screen.getByRole("button", { name: "حفظ المسودة" })); await settle();
    expect(server.content_draft).toBe(EDITED);
    expect(saves()).toHaveLength(1);
  });
});
