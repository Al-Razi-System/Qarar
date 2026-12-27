// @vitest-environment node
import { afterEach, expect, it, vi } from "vitest";

const { rpc } = vi.hoisted(() => ({ rpc: vi.fn() }));
const { scan } = vi.hoisted(() => ({ scan: vi.fn(async () => ({ state: "clean" })) }));
vi.mock("next/headers", () => ({ cookies: async () => ({ get: () => ({ value: "token" }) }) }));
vi.mock("@/shared/api/qarar-server", () => ({
  qararRpcV2: rpc,
  getQararEnv: async () => ({ SUPABASE_URL: "http://storage.test", SERVICE_ROLE_KEY: "private-key" }),
}));
vi.mock("@/shared/security/request-guards", () => ({ rejectUntrustedMutation: () => null }));
vi.mock("@/shared/security/upload-malware-scan", async (importOriginal) => ({ ...await importOriginal<typeof import("@/shared/security/upload-malware-scan")>(), scanUploadForMalware: scan }));
import { GET, POST } from "./route";

const meetingId = "7c000000-0000-0000-0000-000000000001";
const context = { params: Promise.resolve({ meetingId }) };
const pdf = () => new File([new Uint8Array([0x25, 0x50, 0x44, 0x46, 0x2d, 0x31, 0x2e, 0x37, 0x0a])], "minutes.pdf", { type: "application/pdf" });
function upload() {
  const form = new FormData();
  form.set("file", pdf());
  return new Request(`http://localhost/api/admin/meetings/${meetingId}/opening/previous-minutes`, { method: "POST", body: form });
}

afterEach(() => { vi.clearAllMocks(); vi.unstubAllGlobals(); });

it("stores the file under its meeting, registers it and forgets the file it replaced", async () => {
  rpc.mockResolvedValueOnce({ file_name: "minutes.pdf", mime_type: "application/pdf", storage_path: "x", replaced_storage_path: `previous-minutes/${meetingId}/old.pdf` });
  const fetchMock = vi.fn().mockResolvedValue(new Response("{}"));
  vi.stubGlobal("fetch", fetchMock);
  const response = await POST(upload(), context);
  expect(response.status).toBe(200);
  expect(fetchMock.mock.calls[0][0]).toMatch(new RegExp(`/qarar-evidence/previous-minutes/${meetingId}/[0-9a-f-]+\\.pdf$`));
  expect(rpc).toHaveBeenCalledWith("register_previous_minutes_document_v2", expect.objectContaining({ p_meeting_id: meetingId, p_file_name: "minutes.pdf", p_mime_type: "application/pdf" }));
  expect(fetchMock.mock.calls[1][1]).toMatchObject({ method: "DELETE" });
});

it("removes the stored file and says why when the database refuses it", async () => {
  rpc.mockRejectedValueOnce(Object.assign(new Error("محضر الاجتماع السابق معتمد في النظام، فلا حاجة لرفع ملف."), { status: 409 }));
  const fetchMock = vi.fn().mockResolvedValue(new Response("{}"));
  vi.stubGlobal("fetch", fetchMock);
  const response = await POST(upload(), context);
  expect(response.status).toBeGreaterThanOrEqual(400);
  expect(fetchMock.mock.calls.at(-1)?.[1]).toMatchObject({ method: "DELETE" });
});

it("rejects a file that is not an allowed document", async () => {
  const form = new FormData();
  form.set("file", new File([new Uint8Array([1, 2, 3, 4])], "x.exe"));
  const fetchMock = vi.fn();
  vi.stubGlobal("fetch", fetchMock);
  const response = await POST(new Request("http://localhost/x", { method: "POST", body: form }), context);
  expect(response.status).toBe(415);
  expect(fetchMock).not.toHaveBeenCalled();
});

it("serves the file only after the database confirms the viewer may read the meeting", async () => {
  rpc.mockRejectedValueOnce(Object.assign(new Error("لا تملك صلاحية عرض هذا الاجتماع."), { status: 403 }));
  const fetchMock = vi.fn();
  vi.stubGlobal("fetch", fetchMock);
  const response = await GET(new Request("http://localhost/x"), context);
  expect(response.status).toBeGreaterThanOrEqual(400);
  expect(fetchMock).not.toHaveBeenCalled();
});

it("refuses a stored path that does not belong to the meeting", async () => {
  rpc.mockResolvedValueOnce({ storage_path: "tasks/other/x.pdf", mime_type: "application/pdf", file_name: "x.pdf" });
  const response = await GET(new Request("http://localhost/x"), context);
  expect(response.status).toBe(404);
});
