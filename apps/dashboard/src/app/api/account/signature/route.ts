import { randomUUID } from "node:crypto";
import { NextResponse } from "next/server";
import { isConflictCode } from "@/shared/api/conflict";
import { qararRpcV2 } from "@/shared/api/qarar-server";
import { safeAdminError } from "@/shared/security/admin-error";
import { readJsonObject } from "@/shared/security/json-body";
import { rejectUntrustedMutation } from "@/shared/security/request-guards";
import { logEvent } from "@/shared/observability/logger";

export const runtime = "nodejs";
const headers = { "Cache-Control": "private, no-store", "X-Content-Type-Options": "nosniff" };
/** The database accepts a drawing of at most 150000 characters; the request adds only two short fields. */
const MAX_SIGNATURE_REQUEST_BYTES = 160 * 1024;
type Signature = { revision: number; has_signature: boolean; strokes?: unknown; saved?: boolean };

function failure(error: unknown) {
  const traceId = randomUUID();
  const safe = safeAdminError(error, "تعذر حفظ التوقيع. أعد تحميله قبل المحاولة مجددًا.", 503);
  logEvent("warn", "account.signature.failed", { traceId, code: safe.code, cause: error instanceof Error ? error.message : "unknown" });
  return NextResponse.json({ message: safe.message, traceId }, { status: isConflictCode(safe.code) ? 409 : safe.status, headers });
}

/** A drawing is a non-empty list of strokes, each a list of at least two [x, y] number pairs. */
function isDrawing(value: unknown): value is Array<Array<[number, number]>> {
  return Array.isArray(value) && value.length > 0 && value.every((stroke) => Array.isArray(stroke) && stroke.length > 1
    && stroke.every((point) => Array.isArray(point) && point.length === 2 && point.every((n) => typeof n === "number" && Number.isFinite(n))));
}

/** The signed-in user's own saved signature. There is no way to name another user. */
export async function GET() {
  try {
    const result = await qararRpcV2<Signature>("get_my_signature_v2", {});
    return NextResponse.json({ revision: result.revision, has_signature: result.has_signature, strokes: result.has_signature ? result.strokes : null }, { headers });
  } catch (error) { return failure(error); }
}

async function mutate(request: Request, remove: boolean) {
  const denied = rejectUntrustedMutation(request); if (denied) return denied;
  try {
    await qararRpcV2("get_my_signature_v2", {}); // Authenticate before reading untrusted input.
    const body = await readJsonObject(request, { maxBytes: MAX_SIGNATURE_REQUEST_BYTES });
    if (!body.ok) return body.response;
    const { revision, request_id: requestId, strokes } = body.value;
    if ("user_id" in body.value) return NextResponse.json({ message: "طلب التوقيع غير صالح." }, { status: 400, headers });
    if (typeof revision !== "number" || !Number.isSafeInteger(revision) || revision < 0 || typeof requestId !== "string" || !/^[a-f\d]{8}(-[a-f\d]{4}){3}-[a-f\d]{12}$/i.test(requestId)) {
      return NextResponse.json({ message: "أعد تحميل توقيعك المحفوظ قبل تعديله." }, { status: 400, headers });
    }
    if (!remove && !isDrawing(strokes)) return NextResponse.json({ message: "ارسم توقيعك داخل المربع قبل الحفظ." }, { status: 400, headers });
    const result = await qararRpcV2<Signature>("set_my_signature_v2", { p_strokes: remove ? null : strokes, p_expected_revision: revision, p_request_id: requestId });
    if (result.saved !== true || !Number.isInteger(result.revision)) throw new Error("invalid signature receipt");
    return NextResponse.json({ saved: true, revision: result.revision, has_signature: result.has_signature }, { headers });
  } catch (error) { return failure(error); }
}
export async function PUT(request: Request) { return mutate(request, false); }
export async function DELETE(request: Request) { return mutate(request, true); }
