import { afterEach, beforeEach, expect, it, vi } from "vitest";
vi.mock("server-only", () => ({}));
const token = { value: "" };
vi.mock("next/headers", () => ({
  cookies: vi.fn(async () => ({ get: () => ({ value: token.value }) })),
  headers: vi.fn(async () => new Headers()),
}));
import { qararRpc, resetMfaRequirementCache } from "./qarar-server";

function tokenFor(sub: string, aal: string) {
  return `header.${Buffer.from(JSON.stringify({ sub, aal })).toString("base64url")}.signature`;
}

function stubDatabase(requiresMfa: boolean) {
  const fetchMock = vi.fn(async (input: RequestInfo | URL) =>
    String(input).includes("get_my_mfa_requirement_v2") ? Response.json({ requires_mfa: requiresMfa }) : Response.json({ ok: true }));
  vi.stubGlobal("fetch", fetchMock);
  return () => fetchMock.mock.calls.map(([input]) => String(input).split("/rpc/")[1]);
}

beforeEach(() => {
  vi.stubEnv("QARAR_SUPABASE_URL", "http://localhost:55421");
  vi.stubEnv("QARAR_SUPABASE_ANON_KEY", "test");
  resetMfaRequirementCache();
});
afterEach(() => {
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
});

it("asks whether a token needs MFA once, not before every request", async () => {
  token.value = tokenFor("member", "aal1");
  const calls = stubDatabase(false);
  await qararRpc("get_meeting_detail", {});
  await qararRpc("list_meeting_decisions", {});
  expect(calls()).toEqual(["get_my_mfa_requirement_v2", "get_meeting_detail", "list_meeting_decisions"]);
});

it("asks again for a new token", async () => {
  const calls = stubDatabase(false);
  token.value = tokenFor("member", "aal1");
  await qararRpc("get_meeting_detail", {});
  token.value = tokenFor("member-refreshed", "aal1");
  await qararRpc("get_meeting_detail", {});
  expect(calls().filter((name) => name === "get_my_mfa_requirement_v2")).toHaveLength(2);
});

it("refuses a caller who needs MFA without an AAL2 session, every time", async () => {
  token.value = tokenFor("administrator", "aal1");
  const calls = stubDatabase(true);
  await expect(qararRpc("get_meeting_detail", {})).rejects.toThrow("MFA_REQUIRED");
  await expect(qararRpc("get_meeting_detail", {})).rejects.toThrow("MFA_REQUIRED");
  expect(calls()).toEqual(["get_my_mfa_requirement_v2"]);
});

it("does not ask at all for an AAL2 session", async () => {
  token.value = tokenFor("administrator", "aal2");
  const calls = stubDatabase(true);
  await qararRpc("get_meeting_detail", {});
  expect(calls()).toEqual(["get_meeting_detail"]);
});
