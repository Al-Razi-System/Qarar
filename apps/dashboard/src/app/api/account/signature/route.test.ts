// @vitest-environment node
import { beforeEach, expect, it, vi } from "vitest";
const { rpc } = vi.hoisted(() => ({ rpc: vi.fn() }));
vi.mock("@/shared/api/qarar-server", () => ({ qararRpcV2: rpc }));
import { DELETE, GET, PUT } from "./route";
beforeEach(() => { rpc.mockReset(); });
const ID = "86100000-0000-0000-0000-000000000010";
const STROKES = [[[0.1, 0.2], [0.5, 0.6]]];
const request = (method: string, body: unknown) => new Request("http://localhost/api/account/signature", { method, headers: { "Content-Type": "application/json" }, body: typeof body === "string" ? body : JSON.stringify(body) });

it("returns the caller's own signature, private and uncached", async () => {
  rpc.mockResolvedValue({ revision: 2, has_signature: true, strokes: STROKES });
  const response = await GET();
  expect(response.headers.get("Cache-Control")).toContain("no-store");
  expect(await response.json()).toEqual({ revision: 2, has_signature: true, strokes: STROKES });
  expect(rpc).toHaveBeenCalledWith("get_my_signature_v2", {});
});
it("saves a drawing through the checked revision contract", async () => {
  rpc.mockResolvedValueOnce({ revision: 0 }).mockResolvedValueOnce({ saved: true, revision: 1, has_signature: true });
  const response = await PUT(request("PUT", { revision: 0, request_id: ID, strokes: STROKES }));
  expect(response.status).toBe(200);
  expect(rpc).toHaveBeenLastCalledWith("set_my_signature_v2", { p_strokes: STROKES, p_expected_revision: 0, p_request_id: ID });
});
it("deletes by sending no drawing, whatever the body carries", async () => {
  rpc.mockResolvedValueOnce({}).mockResolvedValueOnce({ saved: true, revision: 2, has_signature: false });
  expect((await DELETE(request("DELETE", { revision: 1, request_id: ID, strokes: STROKES }))).status).toBe(200);
  expect(rpc.mock.calls[1][1].p_strokes).toBeNull();
});
it("authenticates before reading the body", async () => {
  rpc.mockRejectedValue(Error("UNAUTHENTICATED"));
  expect((await PUT(request("PUT", "{not json"))).status).toBe(401);
});
it.each([
  ["another user as target", { revision: 0, request_id: ID, strokes: STROKES, user_id: "other" }],
  ["no drawing", { revision: 0, request_id: ID }],
  ["an empty drawing", { revision: 0, request_id: ID, strokes: [] }],
  ["a stroke of one point", { revision: 0, request_id: ID, strokes: [[[0.1, 0.2]]] }],
  ["a point that is not two numbers", { revision: 0, request_id: ID, strokes: [[[0.1, "x"], [0.2, 0.3]]] }],
  ["a missing revision", { request_id: ID, strokes: STROKES }],
  ["a malformed request id", { revision: 0, request_id: "abc", strokes: STROKES }],
])("rejects %s before any write", async (_name, body) => {
  rpc.mockResolvedValue({});
  expect((await PUT(request("PUT", body))).status).toBe(400);
  expect(rpc).toHaveBeenCalledTimes(1);
});
it("rejects an oversized body", async () => {
  rpc.mockResolvedValue({});
  expect((await PUT(request("PUT", { revision: 0, request_id: ID, strokes: STROKES, pad: "x".repeat(200 * 1024) }))).status).toBe(413);
  expect(rpc).toHaveBeenCalledTimes(1);
});
it("answers a stale revision with a conflict and a trace, without the database text", async () => {
  rpc.mockResolvedValueOnce({}).mockRejectedValueOnce(Object.assign(Error("private SQL"), { status: 409, code: "PT409" }));
  const response = await PUT(request("PUT", { revision: 0, request_id: ID, strokes: STROKES }));
  expect(response.status).toBe(409);
  const body = await response.json();
  expect(body.traceId).toBeTruthy();
  expect(JSON.stringify(body)).not.toContain("private SQL");
});
