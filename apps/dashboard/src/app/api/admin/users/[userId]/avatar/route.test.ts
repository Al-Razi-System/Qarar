// @vitest-environment node
import { beforeEach, expect, it, vi } from "vitest";

const { rpc, normalize } = vi.hoisted(() => ({ rpc: vi.fn(), normalize: vi.fn() }));
vi.mock("@/shared/api/qarar-server", () => ({ qararRpcV2: rpc }));
vi.mock("@/shared/security/avatar-image", () => ({ normalizeAvatar: normalize, MAX_AVATAR_BYTES: 2 * 1024 * 1024 }));
vi.mock("@/shared/security/request-guards", () => ({ rejectUntrustedMutation: vi.fn(() => null) }));
vi.mock("@/shared/observability/logger", () => ({ logEvent: vi.fn() }));

import { DELETE, GET, POST } from "./route";

const userId = "76000000-0000-0000-0000-000000000012";
const context = { params: Promise.resolve({ userId }) };
function mutation(method: "POST" | "DELETE", extra?: [string, string | Blob]) {
  const body = new FormData();
  body.set("revision", "0");
  body.set("request_id", "76000000-0000-0000-0000-000000000021");
  if (method === "POST") body.set("file", new File(["image"], "photo.png", { type: "image/png" }));
  if (extra) body.set(extra[0], extra[1]);
  return new Request(`https://app.test/api/admin/users/${userId}/avatar`, { method, body });
}

beforeEach(() => { rpc.mockReset(); normalize.mockReset(); });

it("loads only the path user metadata without avatar bytes", async () => {
  rpc.mockResolvedValue({ user_id: userId, revision: 2, has_image: true });
  const response = await GET(new Request(`https://app.test/api/admin/users/${userId}/avatar?metadata=1`), context);
  expect(response.status).toBe(200);
  expect(await response.json()).toEqual({ user_id: userId, revision: 2, has_image: true });
  expect(rpc).toHaveBeenCalledWith("get_managed_user_avatar_v2", { p_user_id: userId, p_include_content: false });
});

it("serves authorized image bytes privately and inline", async () => {
  rpc.mockResolvedValue({ user_id: userId, revision: 2, has_image: true, content_base64: Buffer.from("jpeg").toString("base64") });
  const response = await GET(new Request(`https://app.test/api/admin/users/${userId}/avatar`), context);
  expect(response.headers.get("Cache-Control")).toContain("no-store");
  expect(response.headers.get("Content-Type")).toBe("image/jpeg");
  expect(await response.text()).toBe("jpeg");
});

it("normalizes then stores against the path user", async () => {
  rpc.mockResolvedValueOnce({ revision: 0, has_image: false }).mockResolvedValueOnce({ saved: true, user_id: userId, revision: 1, has_image: true });
  normalize.mockResolvedValue(Buffer.from("normalized"));
  const response = await POST(mutation("POST"), context);
  expect(response.status).toBe(200);
  expect(rpc).toHaveBeenLastCalledWith("set_managed_user_avatar_v2", {
    p_user_id: userId, p_content_base64: Buffer.from("normalized").toString("base64"),
    p_expected_revision: 0, p_request_id: "76000000-0000-0000-0000-000000000021",
  });
});

it("rejects a body target instead of trusting it", async () => {
  rpc.mockResolvedValue({ revision: 0, has_image: false });
  const response = await DELETE(mutation("DELETE", ["user_id", "76000000-0000-0000-0000-000000000099"]), context);
  expect(response.status).toBe(400);
  expect(rpc).toHaveBeenCalledTimes(1);
});

it("maps a stale revision to a safe conflict with a trace", async () => {
  rpc.mockResolvedValueOnce({ revision: 0, has_image: false }).mockRejectedValueOnce(Object.assign(new Error("internal"), { code: "PT409" }));
  normalize.mockResolvedValue(Buffer.from("normalized"));
  const response = await POST(mutation("POST"), context);
  expect(response.status).toBe(409);
  expect(await response.json()).toMatchObject({ message: expect.not.stringContaining("internal"), traceId: expect.any(String) });
});

it("rejects an invalid path UUID before the RPC", async () => {
  const response = await GET(new Request("https://app.test/api/admin/users/not-a-user/avatar?metadata=1"), { params: Promise.resolve({ userId: "not-a-user" }) });
  expect(response.status).toBe(400);
  expect(rpc).not.toHaveBeenCalled();
});
