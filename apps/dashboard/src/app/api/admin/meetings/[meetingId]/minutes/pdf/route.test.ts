// @vitest-environment node
import { beforeEach, expect, it, vi } from "vitest";
const { rpc, render } = vi.hoisted(() => ({ rpc: vi.fn(), render: vi.fn() }));
vi.mock("@/shared/api/qarar-server", () => ({ qararRpc: rpc }));
vi.mock("node:fs/promises", () => ({ readFile: vi.fn(async () => Buffer.from("png")), default: { readFile: vi.fn(async () => Buffer.from("png")) } }));
vi.mock("@react-pdf/renderer", () => ({ renderToBuffer: render }));
vi.mock("@/features/meetings/pdf/meeting-minutes-document", () => ({ MeetingMinutesDocument: vi.fn(() => null) }));
import { GET } from "./route";

const strokes = [[[0.1, 0.1], [0.5, 0.5]]];
const signed = { id: "a1", approval_status: "approved", updated_at: "x", signature_strokes: strokes };
const unsigned = { id: "a2", approval_status: "pending", updated_at: "x", signature_strokes: null };
function serve(minutes: Record<string, unknown>) {
  rpc.mockImplementation(async (name: string) => name === "get_meeting_detail" ? { id: "m1", meeting_no: "MTG-2026-000002", status: "closed" } : { status: "approved", content_final: "نص", ...minutes });
  return GET(new Request("http://localhost/x"), { params: Promise.resolve({ meetingId: "m1" }) });
}
beforeEach(() => { rpc.mockReset(); render.mockReset(); render.mockResolvedValue(Buffer.from("pdf")); });

it("exports minutes every attendee signed", async () => {
  expect((await serve({ approval_basis: "all_signatures", approvals: [signed] })).status).toBe(200);
});
it("refuses minutes approved by all signatures when a signature is missing", async () => {
  expect((await serve({ approval_basis: "all_signatures", approvals: [signed, unsigned] })).status).toBe(409);
  expect(render).not.toHaveBeenCalled();
});
it("exports minutes the chair approved before all signatures, with attendees who have not signed", async () => {
  const response = await serve({ approval_basis: "chair_before_all_signatures", approvals: [signed, unsigned] });
  expect(response.status).toBe(200);
  expect(response.headers.get("Content-Type")).toBe("application/pdf");
});
it("still refuses a signed approval whose drawing is missing, whatever the basis", async () => {
  expect((await serve({ approval_basis: "chair_before_all_signatures", approvals: [{ ...signed, signature_strokes: null }] })).status).toBe(409);
});
it("refuses minutes that are not approved", async () => {
  expect((await serve({ status: "ready_for_approval", approvals: [signed] })).status).toBe(409);
});

function serveDraft(meetingStatus: string, minutes: Record<string, unknown>) {
  rpc.mockImplementation(async (name: string) => name === "get_meeting_detail" ? { id: "m1", meeting_no: "MTG-2026-000002", status: meetingStatus } : { status: "draft", ...minutes });
  return GET(new Request("http://localhost/x?draft=1"), { params: Promise.resolve({ meetingId: "m1" }) });
}
it("previews the saved draft for its editor, through the official renderer, marked as a draft and without signatures", async () => {
  const { MeetingMinutesDocument } = await import("@/features/meetings/pdf/meeting-minutes-document");
  const response = await serveDraft("waiting_for_minutes", { viewer_can_edit: true, content_draft: "مسودة المحضر", approvals: [signed] });
  expect(response.status).toBe(200);
  expect(response.headers.get("Content-Disposition")).toMatch(/^inline/);
  expect(vi.mocked(MeetingMinutesDocument).mock.lastCall?.[0]).toMatchObject({ draft: true, minutes: { content_final: "مسودة المحضر", approvals: [] } });
});
it("refuses the draft preview to someone who cannot edit the minutes, and once they have left the draft stage", async () => {
  expect((await serveDraft("waiting_for_minutes", { viewer_can_edit: false, content_draft: "مسودة" })).status).toBe(403);
  expect((await serveDraft("waiting_for_approval", { viewer_can_edit: true, content_draft: "مسودة" })).status).toBe(403);
  expect(render).not.toHaveBeenCalled();
});
it("says there is nothing to preview before a draft is saved", async () => {
  expect((await serveDraft("waiting_for_minutes", { viewer_can_edit: true, content_draft: "  " })).status).toBe(409);
});
