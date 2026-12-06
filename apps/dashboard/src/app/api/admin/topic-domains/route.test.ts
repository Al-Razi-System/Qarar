import { beforeEach, expect, it, vi } from "vitest";
vi.mock("@/shared/api/qarar-server", () => ({
  qararRpcV2: vi.fn(),
  QararApiError: class extends Error {
    constructor(message: string, readonly status: number, readonly code?: string) { super(message); }
  },
}));
vi.mock("@/shared/security/request-guards", () => ({ rejectUntrustedMutation: () => null }));
vi.mock("@/shared/observability/logger", () => ({ logEvent: vi.fn() }));
import { qararRpcV2, QararApiError } from "@/shared/api/qarar-server";
import { POST } from "./route";
const send = (contract: string, params: unknown = {}) => POST(new Request("http://localhost/api/admin/topic-domains", { method: "POST", body: JSON.stringify({ contract, params }) }));
beforeEach(() => vi.resetAllMocks());
it("passes an allowed contract and its params to the database", async () => {
  vi.mocked(qararRpcV2).mockResolvedValue({ items: [] });
  const response = await send("save_topic_domain_v2", { p_domain_id: null, p_name_ar: "الشؤون القانونية" });
  expect(response.status).toBe(200);
  expect(qararRpcV2).toHaveBeenCalledWith("save_topic_domain_v2", { p_domain_id: null, p_name_ar: "الشؤون القانونية" });
});
it("refuses any contract outside the five domain contracts", async () => {
  const response = await send("admin_create_topic_category");
  expect(response.status).toBe(400);
  expect(qararRpcV2).not.toHaveBeenCalled();
});
it("shows the Arabic rule the database authored", async () => {
  vi.mocked(qararRpcV2).mockRejectedValue(new QararApiError("لا يُحذف مجال عليه تصنيفات؛ انقلها إلى مجال آخر أولاً.", 400, "55000"));
  const body = await (await send("delete_topic_domain_v2", { p_domain_id: "x" })).json();
  expect(body.error.message).toBe("لا يُحذف مجال عليه تصنيفات؛ انقلها إلى مجال آخر أولاً.");
});
it("keeps a raw technical failure out of the response", async () => {
  vi.mocked(qararRpcV2).mockRejectedValue(new QararApiError("relation topic_classifications_v2 violates constraint", 500, "XX000"));
  const response = await send("delete_topic_domain_v2", { p_domain_id: "x" });
  expect(response.status).toBe(500);
  expect(JSON.stringify(await response.json())).not.toContain("topic_classifications_v2");
});
it("refuses a denied user with a forbidden answer", async () => {
  vi.mocked(qararRpcV2).mockRejectedValue(new QararApiError("permission denied", 403, "42501"));
  expect((await send("list_topic_domains_v2")).status).toBe(403);
});
