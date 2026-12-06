import { NextResponse } from "next/server";
import { qararRpcV2, QararApiError } from "@/shared/api/qarar-server";
import { apiError, apiSuccess, requestId } from "@/shared/api/response";
import { readJsonObject } from "@/shared/security/json-body";
import { safeAdminError } from "@/shared/security/admin-error";
import { rejectUntrustedMutation } from "@/shared/security/request-guards";
import { logEvent } from "@/shared/observability/logger";

const contracts = new Set([
  "list_topic_domains_v2",
  "save_topic_domain_v2",
  "reorder_topic_domains_v2",
  "set_topic_domain_active_v2",
  "delete_topic_domain_v2",
]);

export async function POST(request: Request) {
  const id = requestId(request);
  const originError = rejectUntrustedMutation(request);
  if (originError) return originError;
  const parsed = await readJsonObject(request, { maxBytes: 16 * 1024 });
  if (!parsed.ok) return parsed.response;
  try {
    const contract = typeof parsed.value.contract === "string" ? parsed.value.contract : "";
    if (!contracts.has(contract)) return apiError("العقد المطلوب غير مسموح.", 400, "INVALID_CONTRACT", id);
    const raw = parsed.value.params;
    const params = raw && typeof raw === "object" && !Array.isArray(raw) ? raw as Record<string, unknown> : {};
    return apiSuccess(await qararRpcV2<unknown>(contract, params), id);
  } catch (error) {
    logEvent(error instanceof QararApiError && error.status < 500 ? "warn" : "error", "topic_domains.operation.failed", {
      request_id: id,
      cause: error instanceof Error ? error.message : "UNKNOWN_FAILURE",
      ...(error instanceof QararApiError ? { code: error.code, status: error.status } : {}),
    });
    if (error instanceof QararApiError) {
      const safe = safeAdminError(error, "تعذر تنفيذ عملية المجال.");
      return apiError(safe.message, safe.status, safe.code, id);
    }
    if (error instanceof Error && error.message === "UNAUTHENTICATED") {
      return NextResponse.json({ error: { code: "UNAUTHENTICATED", message: "انتهت الجلسة. سجل الدخول مرة أخرى." } }, { status: 401 });
    }
    return apiError("حدث خطأ غير متوقع أثناء إدارة المجالات.", 500, "INTERNAL_ERROR", id);
  }
}
