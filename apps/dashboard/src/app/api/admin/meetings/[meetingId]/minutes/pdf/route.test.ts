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
