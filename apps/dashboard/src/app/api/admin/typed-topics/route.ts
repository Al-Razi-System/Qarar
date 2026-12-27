import { NextResponse } from "next/server";
import { getQararEnv, qararRpcV2, requireQararSession } from "@/shared/api/qarar-server";
import { readJsonObject } from "@/shared/security/json-body";
import { rejectUntrustedMutation } from "@/shared/security/request-guards";
type Envelope = { ok: boolean; data?: unknown; error_code?: string; message_ar?: string; trace_id: string };
const uuid = (value: unknown): value is string => typeof value === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
function reply(value: Envelope) {
  return NextResponse.json(value.ok ? { data: value.data } : { error: { message: value.message_ar ?? "تعذر إتمام العملية.", traceId: value.trace_id } },
    { status: value.ok ? 200 : value.error_code === "MODEL_PERMISSION_DENIED" ? 403 : value.error_code === "MODEL_VERSION_CONFLICT" || value.error_code === "MODEL_INVALID_STATE" ? 409 : value.error_code === "MODEL_SERVER_FAILURE" ? 500 : 400, headers: { "Cache-Control": "no-store" } });
}
function failure(error: unknown) {
  if (error instanceof Error && error.message === "UNAUTHENTICATED") return NextResponse.json({ error: { message: "انتهت الجلسة؛ سجل الدخول مجددًا." } }, { status: 401 });
  const traceId = crypto.randomUUID();
  console.error("typed-topics failure", { traceId, cause: error });
  return NextResponse.json({ error: { message: "تعذر الاتصال بخدمة الموضوعات.", traceId } }, { status: 502 });
}
export async function GET(request: Request) {
  try {
    await requireQararSession(); const query = new URL(request.url).searchParams;
    const unit = query.get("unitId"), version = query.get("versionId"), draft = query.get("draftId");
    if (query.has("drafts")) return reply(await qararRpcV2<Envelope>("list_my_typed_submission_drafts_v2", {}));
    if (draft !== null) {
      if (!uuid(draft)) return NextResponse.json({ error: { message: "معرّف المسودة غير صالح." } }, { status: 400 });
      return reply(await qararRpcV2<Envelope>("get_my_typed_submission_draft_v2", { p_request_id: draft }));
    }
    if ((unit !== null && !uuid(unit)) || (version !== null && (!uuid(version) || !unit))) return NextResponse.json({ error: { message: "المجلس أو التصنيف غير صالح." } }, { status: 400 });
    if (!unit) return NextResponse.json({ data: await qararRpcV2("get_typed_topic_form_options_v2", {}) }, { headers: { "Cache-Control": "no-store" } });
    return reply(await qararRpcV2<Envelope>(version ? "prepare_typed_topic_v2" : "list_effective_topic_types_v2", version ? { p_version_id: version, p_unit_id: unit } : { p_origin_governance_unit_id: unit }));
  } catch (error) { return failure(error); }
}
export async function POST(request: Request) {
  const origin = rejectUntrustedMutation(request); if (origin) return origin;
  try {
    await requireQararSession(); const parsed = await readJsonObject(request); if (!parsed.ok) return parsed.response;
    if (parsed.value.action === "submit") {
      if (!uuid(parsed.value.requestId)) return NextResponse.json({error:{message:"معرّف الطلب غير صالح."}},{status:400});
      return reply(await qararRpcV2<Envelope>("submit_typed_submission_v2",{p_request_id:parsed.value.requestId}));
    }
    if (parsed.value.action === "submit_scheduled") {
      if (!uuid(parsed.value.requestId) || !uuid(parsed.value.meetingId) || !uuid(parsed.value.occurrenceId)) {
        return NextResponse.json({error:{message:"بيانات الاجتماع أو المقترح الدوري غير صالحة."}},{status:400});
      }
      return reply(await qararRpcV2<Envelope>("submit_scheduled_agenda_proposal_v2",{
        p_request_id:parsed.value.requestId,
        p_meeting_id:parsed.value.meetingId,
        p_occurrence_id:parsed.value.occurrenceId,
      }));
    }
    const { title, description, versionId, unitId, requestId } = parsed.value;
    if (!uuid(versionId) || !uuid(unitId) || !uuid(requestId) || typeof title !== "string" || title.trim().length < 5 || title.length > 300 || typeof description !== "string" || description.trim().length < 10 || description.length > 10000) return NextResponse.json({ error: { message: "أكمل المجلس والتصنيف وعنوان الموضوع ووصفه." } }, { status: 400 });
    const input={title:title.trim(),description:description.trim(),versionId,unitId,evidence:parsed.value.evidence??[]};
    if (parsed.value.action === "save_draft") return reply(await qararRpcV2<Envelope>("save_typed_submission_draft_v2",{p_request_id:requestId,p_input:input}));
    if (parsed.value.action === "prepare") return reply(await qararRpcV2<Envelope>("prepare_typed_submission_v2",{p_request_id:requestId,p_input:input}));
    return reply(await qararRpcV2<Envelope>("create_topic_from_type_v2", { p_title_ar: title.trim(), p_description: description.trim(), p_topic_type_version_id: versionId, p_current_unit_id: unitId, p_client_request_id: requestId }));
  } catch (error) { return failure(error); }
}
/** Deletes the caller's own unsubmitted draft, then the objects its files pointed to. */
export async function DELETE(request: Request) {
  const origin = rejectUntrustedMutation(request); if (origin) return origin;
  try {
    await requireQararSession();
    const id = new URL(request.url).searchParams.get("draftId");
    if (!uuid(id)) return NextResponse.json({ error: { message: "معرّف المسودة غير صالح." } }, { status: 400 });
    const removed = await qararRpcV2<Envelope & { data?: { request_id: string; paths: string[] } }>("delete_my_typed_submission_draft_v2", { p_request_id: id });
    if (!removed.ok || !removed.data) return reply(removed);
    if (removed.data.paths.length) {
      // The draft is already gone: a storage failure leaves an unreachable private object, logged for cleanup.
      const env = await getQararEnv();
      const results = await Promise.allSettled(removed.data.paths.map(path => fetch(`${env.SUPABASE_URL}/storage/v1/object/qarar-evidence/${path}`, { method: "DELETE", headers: { apikey: env.SERVICE_ROLE_KEY, Authorization: `Bearer ${env.SERVICE_ROLE_KEY}` } })));
      results.forEach((result, index) => { if (result.status === "rejected" || (!result.value.ok && result.value.status !== 404)) console.error("typed-topic-draft cleanup", { draftId: id, path: removed.data?.paths[index], cause: result.status === "rejected" ? result.reason : result.value.status }); });
    }
    return NextResponse.json({ data: { request_id: removed.data.request_id } });
  } catch (error) { return failure(error); }
}
