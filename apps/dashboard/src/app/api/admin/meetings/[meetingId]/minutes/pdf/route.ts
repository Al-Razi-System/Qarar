import { readFile } from "node:fs/promises";
import path from "node:path";
import { renderToBuffer } from "@react-pdf/renderer";
import { qararRpc, qararRpcV2 } from "@/shared/api/qarar-server";
import { safeAdminError } from "@/shared/security/admin-error";
import type { MeetingDetail, MeetingMinutes } from "@/features/meetings/model/meeting";
import { MeetingMinutesDocument, type AmendmentStatement } from "@/features/meetings/pdf/meeting-minutes-document";
import { asMinutesAmendments } from "@/features/meetings/model/minutes-amendments";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

export async function GET(request: Request, context: { params: Promise<{ meetingId: string }> }) {
  try {
    const { meetingId } = await context.params;
    const [meeting, minutes, letterheadBuffer] = await Promise.all([
      qararRpc<MeetingDetail>("get_meeting_detail", { p_meeting_id: meetingId }),
      qararRpc<MeetingMinutes>("get_meeting_minutes", { p_meeting_id: meetingId }),
      readFile(path.join(process.cwd(), "public/brand/razi-letterhead.png")),
    ]);
    // The writer's preview: the saved draft on the same letterhead and through the same renderer as the
    // official file, marked as a draft and without signatures. Only whoever may edit the minutes sees it.
    if (new URL(request.url).searchParams.get("draft") === "1") {
      if (meeting.status !== "waiting_for_minutes" || !minutes.viewer_can_edit) {
        return Response.json({ error: { message: "معاينة المسودة متاحة لمن يحرر المحضر قبل إرساله للمصادقة." } }, { status: 403 });
      }
      if (!minutes.content_draft?.trim()) return Response.json({ error: { message: "لا توجد مسودة محفوظة لمعاينتها بعد." } }, { status: 409 });
      const preview = { ...minutes, content_final: minutes.content_draft, approvals: [], approved_at: null, approval_basis: null, final_content_hash: null } as unknown as MeetingMinutes;
      const draftPdf = await renderToBuffer(MeetingMinutesDocument({ meeting, minutes: preview, letterhead: `data:image/png;base64,${letterheadBuffer.toString("base64")}`, draft: true }) as Parameters<typeof renderToBuffer>[0]);
      return new Response(new Uint8Array(draftPdf), { headers: {
        "Content-Type": "application/pdf", "Content-Disposition": 'inline; filename="minutes-draft-preview.pdf"',
        "Cache-Control": "private, no-store, no-cache, must-revalidate, max-age=0", "Pragma": "no-cache", "Expires": "0",
      } });
    }
    if (!["closed", "archived"].includes(meeting.status) || minutes.status !== "approved" || !minutes.content_final) {
      return Response.json({ error: { message: "لا يمكن تصدير المحضر قبل اكتمال المصادقات وإغلاق الاجتماع." } }, { status: 409 });
    }
    // When the council chair approved before all signatures, an attendee without a signature is printed as not having signed.
    const approvedByChair = minutes.approval_basis === "chair_before_all_signatures";
    if ((minutes.approvals ?? []).some((approval) => approval.approval_status === "approved" ? !approval.signature_strokes?.length : !approvedByChair)) {
      return Response.json({ error: { message: "بيانات التواقيع المعتمدة غير مكتملة." } }, { status: 409 });
    }
    const letterhead = `data:image/png;base64,${letterheadBuffer.toString("base64")}`;
    const amendments = asMinutesAmendments(await qararRpcV2("get_minutes_amendments_v2", { p_meeting_id: meetingId }));
    const applied: AmendmentStatement[] = amendments.applied;
    // The chair's or rapporteur's preview of an amendment before both sign: the amended text, stated as not yet signed.
    const amendmentId = new URL(request.url).searchParams.get("amendment");
    if (amendmentId) {
      const open = amendments.open;
      if (!open || open.id !== amendmentId) {
        return Response.json({ error: { message: "معاينة التعديل متاحة لرئيس المجلس ومقرره أثناء تحريره." } }, { status: 403 });
      }
      const pending: AmendmentStatement = { amendment_no: open.amendment_no, kind: open.kind, reason: open.reason, applied_at: null,
        chair_name_ar: open.chair_signed_at ? open.chair_name_ar : null, chair_signature_strokes: null,
        rapporteur_name_ar: open.rapporteur_signed_at ? open.rapporteur_name_ar : null, rapporteur_signature_strokes: null };
      const previewPdf = await renderToBuffer(MeetingMinutesDocument({ meeting, minutes: { ...minutes, content_final: open.content }, letterhead,
        draft: true, draftLabel: "معاينة تعديل لم يُوقَّع بعد", amendments: [...applied, pending] }) as Parameters<typeof renderToBuffer>[0]);
      return new Response(new Uint8Array(previewPdf), { headers: {
        "Content-Type": "application/pdf", "Content-Disposition": 'inline; filename="minutes-amendment-preview.pdf"',
        "Cache-Control": "private, no-store, no-cache, must-revalidate, max-age=0", "Pragma": "no-cache", "Expires": "0",
      } });
    }
    const document = MeetingMinutesDocument({ meeting, minutes, letterhead, amendments: applied });
    const pdf = await renderToBuffer(document as Parameters<typeof renderToBuffer>[0]);
    const safeNumber = (meeting.meeting_no ?? meeting.id).replace(/[^A-Za-z0-9_-]/g, "-");
    return new Response(new Uint8Array(pdf), {
      headers: {
        "Content-Type": "application/pdf",
        "Content-Disposition": `attachment; filename="${safeNumber}-minutes.pdf"; filename*=UTF-8''${encodeURIComponent(`محضر-${meeting.meeting_no ?? meeting.id}.pdf`)}`,
        "Cache-Control": "private, no-store, no-cache, must-revalidate, max-age=0",
        "Pragma": "no-cache",
        "Expires": "0",
      },
    });
  } catch (error) {
    const safeError = safeAdminError(error, "تعذر إنشاء ملف المحضر.", 500);
    return Response.json({ error: { code: safeError.code, message: safeError.message } }, { status: safeError.status });
  }
}
