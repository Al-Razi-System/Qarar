import { randomUUID } from "node:crypto";
import { cookies } from "next/headers";
import { NextResponse } from "next/server";
import { getQararEnv, qararRpcV2 } from "@/shared/api/qarar-server";
import { safeAdminError } from "@/shared/security/admin-error";
import {
  contentTypeForStoredAttachment,
  detectAllowedUploadMime,
  extensionForUploadMime,
  inspectMultipartRequestSize,
  MAX_UPLOAD_BYTES,
} from "@/shared/security/upload-security";
import { scanUploadForMalware } from "@/shared/security/upload-malware-scan";
import { rejectUntrustedMutation } from "@/shared/security/request-guards";

export const runtime = "nodejs";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
type Context = { params: Promise<{ meetingId: string }> };
type StoredDocument = { storage_path: string; mime_type: string; file_name: string };
type RegisteredDocument = StoredDocument & { replaced_storage_path: string | null };

async function authenticated() { return Boolean((await cookies()).get("qarar_access_token")?.value); }
const failure = (message: string, status: number) => NextResponse.json({ error: { message } }, { status });

async function storage(path: string, init: RequestInit = {}) {
  const env = await getQararEnv();
  if (!env.SERVICE_ROLE_KEY) return null;
  return fetch(`${env.SUPABASE_URL}/storage/v1/object/qarar-evidence/${path}`, {
    ...init,
    headers: { apikey: env.SERVICE_ROLE_KEY, Authorization: `Bearer ${env.SERVICE_ROLE_KEY}`, ...(init.headers ?? {}) },
  });
}

function rpcFailure(error: unknown, fallback: string) {
  const safe = safeAdminError(error, fallback, 500);
  return failure(safe.message, safe.status);
}

/** Stores the previous meeting's minutes: the chair or rapporteur only, checked by the database after the store accepts the file. */
export async function POST(request: Request, context: Context) {
  const originError = rejectUntrustedMutation(request);
  if (originError) return originError;
  if (!(await authenticated())) return failure("انتهت الجلسة.", 401);
  const { meetingId } = await context.params;
  if (!UUID.test(meetingId)) return failure("رابط الاجتماع غير صالح.", 400);

  const requestSize = await inspectMultipartRequestSize(request);
  if (requestSize === "invalid_content_length") return failure("رأس حجم الطلب غير صالح.", 400);
  if (requestSize === "invalid_body") return failure("جسم طلب الرفع غير صالح.", 400);
  if (requestSize === "too_large") return failure("حجم طلب الرفع يتجاوز الحد المسموح.", 413);

  let form: FormData;
  try {
    form = await request.formData();
  } catch {
    return failure("تعذر قراءة بيانات الرفع.", 400);
  }
  const file = form.get("file");
  if (!(file instanceof File)) return failure("اختر ملف المحضر السابق.", 400);
  if (file.size <= 0 || file.size > MAX_UPLOAD_BYTES) return failure("حجم الملف يجب ألا يتجاوز 25 ميجابايت.", 413);
  const mimeType = await detectAllowedUploadMime(file);
  if (!mimeType) return failure("الملفات المسموحة: PDF أو PNG أو JPEG أو DOCX أصلية.", 415);
  const malwareScan = await scanUploadForMalware(file);
  if (malwareScan.state === "infected") return failure("رُفض الملف لأسباب أمنية.", 422);
  if (malwareScan.state === "unavailable") return failure("فحص أمان الملفات غير متاح حالياً. لم يُخزّن الملف.", 503);

  const path = `previous-minutes/${meetingId}/${randomUUID()}${extensionForUploadMime(mimeType)}`;
  const put = await storage(path, { method: "POST", headers: { "Content-Type": mimeType, "x-upsert": "false" }, body: await file.arrayBuffer() });
  if (!put) return failure("مخزن الملفات غير مهيأ.", 503);
  if (!put.ok) return failure("تعذر رفع الملف إلى المخزن الخاص.", 502);
  try {
    const document = await qararRpcV2<RegisteredDocument>("register_previous_minutes_document_v2", {
      p_meeting_id: meetingId, p_file_name: file.name, p_storage_path: path, p_mime_type: mimeType, p_file_size_bytes: file.size,
    });
    // The file it replaced is no longer referenced; the private store forgets it.
    if (document.replaced_storage_path) await storage(document.replaced_storage_path, { method: "DELETE" });
    return NextResponse.json({ data: { file_name: document.file_name, mime_type: document.mime_type } });
  } catch (error) {
    await storage(path, { method: "DELETE" });
    return rpcFailure(error, "تعذر تسجيل المحضر السابق.");
  }
}

/** Serves the uploaded minutes to whoever may read the meeting. */
export async function GET(request: Request, context: Context) {
  if (!(await authenticated())) return failure("انتهت الجلسة.", 401);
  const { meetingId } = await context.params;
  if (!UUID.test(meetingId)) return failure("رابط الاجتماع غير صالح.", 400);
  let document: StoredDocument;
  try {
    document = await qararRpcV2<StoredDocument>("get_previous_minutes_document_v2", { p_meeting_id: meetingId });
  } catch (error) {
    return rpcFailure(error, "تعذر الوصول إلى المحضر السابق.");
  }
  if (!document.storage_path.startsWith(`previous-minutes/${meetingId}/`)) return failure("الملف غير مرتبط بهذا الاجتماع.", 404);
  const contentType = contentTypeForStoredAttachment(document.storage_path);
  const inline = new URL(request.url).searchParams.get("disposition") === "inline" && (contentType === "application/pdf" || contentType.startsWith("image/"));
  const stored = await storage(document.storage_path, { cache: "no-store" });
  if (!stored?.ok || !stored.body) return failure("الملف غير موجود.", 404);
  return new NextResponse(stored.body, { headers: { "Content-Type": contentType, "Content-Disposition": inline ? "inline" : "attachment", "X-Content-Type-Options": "nosniff", "Cache-Control": "private, no-store" } });
}
