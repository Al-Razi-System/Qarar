import { afterEach, expect, it, vi } from "vitest";
const { rpc, session } = vi.hoisted(() => ({ rpc: vi.fn(), session: vi.fn() }));
vi.mock("@/shared/api/qarar-server", () => ({ qararRpcV2: rpc, qararRpc: rpc, requireQararSession: session, getQararEnv: async () => ({ SUPABASE_URL: "http://storage.test", SERVICE_ROLE_KEY: "private-key" }) }));
import { DELETE, GET, POST } from "./route";
afterEach(() => { vi.clearAllMocks(); vi.unstubAllEnvs(); vi.unstubAllGlobals(); });
const id = "79000000-0000-0000-0000-000000000011";
it("loads council-only contextual options from the typed contract", async () => {
  rpc.mockResolvedValue({ governance_units: [] });
  const response = await GET(new Request("http://localhost/api/admin/typed-topics"));
  expect(response.status).toBe(200);
  expect(rpc).toHaveBeenCalledWith("get_typed_topic_form_options_v2", {});
  expect(await response.json()).toEqual({ data: { governance_units: [] } });
});
it("validates identities before looking up available types", async () => {
  expect((await GET(new Request("http://localhost/api/admin/typed-topics?unitId=bad"))).status).toBe(400);
  expect(rpc).not.toHaveBeenCalled();
});
it("uses explicit typed submission and returns conflict trace", async () => {
  rpc.mockResolvedValue({ ok: false, error_code: "MODEL_VERSION_CONFLICT", message_ar: "تعارض الطلب.", trace_id: "trace" });
  const response = await POST(new Request("http://localhost/api/admin/typed-topics", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ title: "عنوان الموضوع", description: "وصف الموضوع الكامل", versionId: id, unitId: id, requestId: id }) }));
  expect(response.status).toBe(409);
  expect((await response.json()).error.traceId).toBe("trace");
  expect(rpc).toHaveBeenCalledWith("create_topic_from_type_v2", expect.objectContaining({ p_topic_type_version_id: id, p_client_request_id: id }));
});
it("submits a completed periodic proposal into its meeting through the atomic contract", async () => {
  rpc.mockResolvedValue({ ok: true, data: { topic_id: id, agenda_item_id: id }, trace_id: "trace" });
  const response = await POST(new Request("http://localhost/api/admin/typed-topics", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ action: "submit_scheduled", requestId: id, meetingId: id, occurrenceId: id }),
  }));
  expect(response.status).toBe(200);
  expect(rpc).toHaveBeenCalledWith("submit_scheduled_agenda_proposal_v2", {
    p_request_id: id,
    p_meeting_id: id,
    p_occurrence_id: id,
  });
});
it("rejects malformed periodic proposal identities before calling the database", async () => {
  const response = await POST(new Request("http://localhost/api/admin/typed-topics", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ action: "submit_scheduled", requestId: id, meetingId: "bad", occurrenceId: id }),
  }));
  expect(response.status).toBe(400);
  expect(rpc).not.toHaveBeenCalled();
});
it("saves and reloads an editable typed-topic draft for its owner", async () => {
  rpc.mockResolvedValueOnce({ ok: true, data: { request_id: id, status: "draft", files: [] }, trace_id: "trace" });
  const saved = await POST(new Request("http://localhost/api/admin/typed-topics", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ action: "save_draft", title: "عنوان الموضوع", description: "وصف الموضوع الكامل", versionId: id, unitId: id, requestId: id }),
  }));
  expect(saved.status).toBe(200);
  expect(rpc).toHaveBeenCalledWith("save_typed_submission_draft_v2", expect.objectContaining({ p_request_id: id }));

  rpc.mockResolvedValueOnce({ ok: true, data: { request_id: id, status: "draft", files: [] }, trace_id: "trace" });
  const loaded = await GET(new Request(`http://localhost/api/admin/typed-topics?draftId=${id}`));
  expect(loaded.status).toBe(200);
  expect(rpc).toHaveBeenLastCalledWith("get_my_typed_submission_draft_v2", { p_request_id: id });
});
it("does not accept cross-origin mutations", async () => {
  vi.stubEnv("APP_ORIGIN", "https://devqarar.prideidea.com");
  const response = await POST(new Request("http://localhost/api/admin/typed-topics", { method: "POST", headers: { Origin: "https://attacker.example", "Content-Type": "application/json" }, body: "{}" }));
  expect(response.status).toBe(403); expect(rpc).not.toHaveBeenCalled();
});

it("lists the caller's drafts through their contract", async () => {
  rpc.mockResolvedValue({ ok: true, data: [{ request_id: id }], trace_id: "trace" });
  const response = await GET(new Request("http://localhost/api/admin/typed-topics?drafts=1"));
  expect(rpc).toHaveBeenCalledWith("list_my_typed_submission_drafts_v2", {}); expect(await response.json()).toEqual({ data: [{ request_id: id }] });
});
it("deletes a draft's records before its stored files, and touches no storage when the database refuses", async () => {
  const storage = vi.fn(async (..._call: [string, RequestInit?]) => new Response(null, { status: 200 })); vi.stubGlobal("fetch", storage);
  const remove = () => DELETE(new Request(`http://localhost/api/admin/typed-topics?draftId=${id}`, { method: "DELETE" }));
  rpc.mockResolvedValueOnce({ ok: false, error_code: "MODEL_INVALID_STATE", message_ar: "قُدِّم هذا الموضوع", trace_id: "trace" });
  expect((await remove()).status).toBe(409); expect(storage).not.toHaveBeenCalled();
  rpc.mockResolvedValueOnce({ ok: true, data: { request_id: id, paths: ["topic-preparations/x/1.pdf"] }, trace_id: "trace" });
  const response = await remove();
  expect(await response.json()).toEqual({ data: { request_id: id } });
  expect(storage).toHaveBeenCalledWith("http://storage.test/storage/v1/object/qarar-evidence/topic-preparations/x/1.pdf", expect.objectContaining({ method: "DELETE" }));
});
it("refuses a cross-origin draft deletion before reading the session", async () => {
  vi.stubEnv("APP_ORIGIN", "https://devqarar.prideidea.com");
  expect((await DELETE(new Request(`http://localhost/api/admin/typed-topics?draftId=${id}`, { method: "DELETE", headers: { Origin: "https://attacker.test" } }))).status).toBe(403);
  expect(session).not.toHaveBeenCalled();
});
