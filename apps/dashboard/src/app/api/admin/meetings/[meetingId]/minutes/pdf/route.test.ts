// @vitest-environment node
import { beforeEach, expect, it, vi } from "vitest";
const { rpc, rpcV2, render } = vi.hoisted(() => ({ rpc: vi.fn(), rpcV2: vi.fn(), render: vi.fn() }));
vi.mock("@/shared/api/qarar-server", () => ({ qararRpc: rpc, qararRpcV2: rpcV2 }));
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
beforeEach(() => { rpc.mockReset(); render.mockReset(); render.mockResolvedValue(Buffer.from("pdf")); rpcV2.mockReset(); rpcV2.mockResolvedValue({ viewer_role: null, viewer_can_amend: false, open: null, applied: [] }); });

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

const appliedAmendment = { id: "x1", amendment_no: 1, kind: "spelling", reason: "تصحيح اسم الطالب", applied_at: "2026-12-14T10:00:00Z", chair_name_ar: "الرئيس",
  chair_signed_at: "2026-12-14T10:00:00Z", chair_signature_strokes: strokes, rapporteur_name_ar: "المقرر", rapporteur_signed_at: "2026-12-14T09:00:00Z", rapporteur_signature_strokes: strokes };
it("states the applied amendments on the official file", async () => {
  const { MeetingMinutesDocument } = await import("@/features/meetings/pdf/meeting-minutes-document");
  rpcV2.mockResolvedValue({ viewer_role: null, viewer_can_amend: false, open: null, applied: [appliedAmendment] });
  expect((await serve({ approval_basis: "all_signatures", approvals: [signed] })).status).toBe(200);
  expect(vi.mocked(MeetingMinutesDocument).mock.lastCall?.[0]).toMatchObject({ amendments: [{ amendment_no: 1, chair_name_ar: "الرئيس", rapporteur_name_ar: "المقرر" }] });
});
it("previews an open amendment for its chair or rapporteur, and refuses it to anyone else", async () => {
  const { MeetingMinutesDocument } = await import("@/features/meetings/pdf/meeting-minutes-document");
  const open = { id: "o1", amendment_no: 2, kind: "wording", reason: "تحسين الصياغة", status: "draft", content: "النص المعدّل", content_before: "نص", updated_at: "v",
    chair_name_ar: null, chair_signed_at: null, rapporteur_name_ar: null, rapporteur_signed_at: null, viewer_signed: false, viewer_slot_taken: false };
  rpc.mockImplementation(async (name: string) => name === "get_meeting_detail" ? { id: "m1", meeting_no: "MTG-2026-000002", status: "closed" } : { status: "approved", content_final: "نص", approval_basis: "all_signatures", approvals: [signed] });
  rpcV2.mockResolvedValue({ viewer_role: "chair", viewer_can_amend: true, open, applied: [appliedAmendment] });
  const preview = await GET(new Request("http://localhost/x?amendment=o1"), { params: Promise.resolve({ meetingId: "m1" }) });
  expect(preview.status).toBe(200);
  expect(vi.mocked(MeetingMinutesDocument).mock.lastCall?.[0]).toMatchObject({ draft: true, minutes: { content_final: "النص المعدّل" },
    amendments: [{ amendment_no: 1 }, { amendment_no: 2, applied_at: null }] });
  rpcV2.mockResolvedValue({ viewer_role: null, viewer_can_amend: false, open: null, applied: [] });
  expect((await GET(new Request("http://localhost/x?amendment=o1"), { params: Promise.resolve({ meetingId: "m1" }) })).status).toBe(403);
});
