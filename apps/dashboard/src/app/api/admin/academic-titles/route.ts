import { qararRpcV2 } from "@/shared/api/qarar-server";
import { apiError, apiSuccess, requestId } from "@/shared/api/response";
import { readJsonObject } from "@/shared/security/json-body";
import { safeAdminError } from "@/shared/security/admin-error";
import { rejectUntrustedMutation } from "@/shared/security/request-guards";

// Titles are managed by the system administrator; the database refuses everyone else.
const contracts = new Set(["list_academic_titles_v2", "list_user_academic_titles_v2", "save_academic_title_v2", "set_user_academic_title_v2", "set_member_display_order_v2", "get_member_display_order_v2"]);

export async function POST(request: Request) {
  const id = requestId(request);
  const originError = rejectUntrustedMutation(request);
  if (originError) return originError;
  const parsed = await readJsonObject(request, { maxBytes: 16 * 1024 });
  if (!parsed.ok) return parsed.response;
  const contract = typeof parsed.value.contract === "string" ? parsed.value.contract : "";
  if (!contracts.has(contract)) return apiError("العقد المطلوب غير مسموح.", 400, "INVALID_CONTRACT", id);
  const params = parsed.value.params && typeof parsed.value.params === "object" && !Array.isArray(parsed.value.params) ? parsed.value.params as Record<string, unknown> : {};
  try {
    return apiSuccess(await qararRpcV2<unknown>(contract, params), id);
  } catch (error) {
    const safe = safeAdminError(error, "تعذر تنفيذ العملية.");
    return apiError(safe.message, safe.status, safe.code, id);
  }
}
