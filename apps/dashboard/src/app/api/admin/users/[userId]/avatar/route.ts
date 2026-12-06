import { randomUUID } from "node:crypto";
import { NextResponse } from "next/server";
import { isConflictCode } from "@/shared/api/conflict";
import { qararRpcV2 } from "@/shared/api/qarar-server";
import { logEvent } from "@/shared/observability/logger";
import { safeAdminError } from "@/shared/security/admin-error";
import { normalizeAvatar, MAX_AVATAR_BYTES } from "@/shared/security/avatar-image";
import { rejectUntrustedMutation } from "@/shared/security/request-guards";

export const runtime = "nodejs";

const responseHeaders = {
  "Cache-Control": "private, no-store",
  "X-Content-Type-Options": "nosniff",
};
const uuidPattern = /^[a-f\d]{8}(-[a-f\d]{4}){3}-[a-f\d]{12}$/i;
type Context = { params: Promise<{ userId: string }> };
type AvatarResult = {
  user_id: string;
  revision: number;
  has_image: boolean;
  content_base64?: string | null;
  saved?: boolean;
};

function invalidTarget() {
  return NextResponse.json({ message: "معرّف المستخدم غير صالح." }, { status: 400, headers: responseHeaders });
}

function failure(error: unknown) {
  const traceId = randomUUID();
  const safe = safeAdminError(error, "تعذر تحديث صورة المستخدم. أعد تحميلها قبل المحاولة مجددًا.", 503);
  logEvent("warn", "users.avatar.failed", {
    traceId,
    code: safe.code,
    cause: error instanceof Error ? error.message : "unknown",
  });
  const status = isConflictCode(safe.code)
    ? 409
    : safe.code === "42501"
      ? 403
      : safe.code === "P0002"
        ? 404
        : safe.status;
  return NextResponse.json({ message: safe.message, traceId }, { status, headers: responseHeaders });
}

async function target(context: Context) {
  const { userId } = await context.params;
  return uuidPattern.test(userId) ? userId : null;
}

export async function GET(request: Request, context: Context) {
  const userId = await target(context);
  if (!userId) return invalidTarget();
  try {
    const metadata = new URL(request.url).searchParams.has("metadata");
    const result = await qararRpcV2<AvatarResult>("get_managed_user_avatar_v2", {
      p_user_id: userId,
      p_include_content: !metadata,
    });
    if (metadata) {
      return NextResponse.json(
        { user_id: result.user_id, revision: result.revision, has_image: result.has_image },
        { headers: responseHeaders },
      );
    }
    if (!result.content_base64) return new NextResponse(null, { status: 204, headers: responseHeaders });
    return new NextResponse(new Uint8Array(Buffer.from(result.content_base64, "base64")), {
      headers: {
        ...responseHeaders,
        "Content-Type": "image/jpeg",
        "Content-Disposition": "inline",
      },
    });
  } catch (error) {
    return failure(error);
  }
}

async function readBoundedForm(request: Request) {
  const declared = request.headers.get("content-length");
  if (declared && (!/^\d+$/.test(declared) || Number(declared) > MAX_AVATAR_BYTES + 16_384)) return null;
  const reader = request.body?.getReader();
  if (!reader) return null;
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.length;
      if (size > MAX_AVATAR_BYTES + 16_384) {
        await reader.cancel();
        return null;
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  return new Response(Buffer.concat(chunks), {
    headers: { "Content-Type": request.headers.get("content-type") ?? "" },
  }).formData().catch(() => null);
}

async function mutate(request: Request, context: Context, remove: boolean) {
  const denied = rejectUntrustedMutation(request);
  if (denied) return denied;
  const userId = await target(context);
  if (!userId) return invalidTarget();
  try {
    // Permission and tenant boundary are checked before parsing untrusted image bytes.
    await qararRpcV2("get_managed_user_avatar_v2", { p_user_id: userId, p_include_content: false });
    const form = await readBoundedForm(request);
    if (!form) {
      return NextResponse.json({ message: "طلب الصورة غير صالح أو يتجاوز الحد المسموح." }, { status: 413, headers: responseHeaders });
    }
    if (form.has("user_id")) {
      return NextResponse.json({ message: "لا يُسمح بتحديد المستخدم داخل الطلب." }, { status: 400, headers: responseHeaders });
    }
    const revision = String(form.get("revision") ?? "");
    const requestId = String(form.get("request_id") ?? "");
    if (!/^\d+$/.test(revision) || !Number.isSafeInteger(Number(revision)) || !uuidPattern.test(requestId)) {
      return NextResponse.json({ message: "أعد تحميل صورة المستخدم قبل تعديلها." }, { status: 400, headers: responseHeaders });
    }
    let content: string | null = null;
    if (!remove) {
      const file = form.get("file");
      if (!(file instanceof File)) {
        return NextResponse.json({ message: "اختر صورة أولًا." }, { status: 400, headers: responseHeaders });
      }
      if (file.size > MAX_AVATAR_BYTES) {
        return NextResponse.json({ message: "حجم الصورة يتجاوز الحد المسموح." }, { status: 413, headers: responseHeaders });
      }
      try {
        content = (await normalizeAvatar(file)).toString("base64");
      } catch (error) {
        return NextResponse.json(
          { message: error instanceof Error ? error.message : "الصورة غير صالحة." },
          { status: 400, headers: responseHeaders },
        );
      }
    }
    const result = await qararRpcV2<AvatarResult>("set_managed_user_avatar_v2", {
      p_user_id: userId,
      p_content_base64: content,
      p_expected_revision: Number(revision),
      p_request_id: requestId,
    });
    if (result.saved !== true || result.user_id !== userId || !Number.isInteger(result.revision)) {
      throw new Error("invalid managed avatar receipt");
    }
    return NextResponse.json(result, { headers: responseHeaders });
  } catch (error) {
    return failure(error);
  }
}

export async function POST(request: Request, context: Context) {
  return mutate(request, context, false);
}

export async function DELETE(request: Request, context: Context) {
  return mutate(request, context, true);
}
