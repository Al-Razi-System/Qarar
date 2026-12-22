import { qararRpc } from "@/shared/api/qarar-server";
import { safeAdminError } from "@/shared/security/admin-error";
import type { MeetingDetail, MeetingMinutes } from "@/features/meetings/model/meeting";
import { minutesWordDocument } from "@/features/meetings/model/minutes-word";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

/** The minutes as a Word document: the approved text, or the saved draft for whoever may edit it. */
export async function GET(_request: Request, context: { params: Promise<{ meetingId: string }> }) {
  try {
    const { meetingId } = await context.params;
    const [meeting, minutes] = await Promise.all([
      qararRpc<MeetingDetail>("get_meeting_detail", { p_meeting_id: meetingId }),
      qararRpc<MeetingMinutes>("get_meeting_minutes", { p_meeting_id: meetingId }),
    ]);
    const approved = minutes.status === "approved" && Boolean(minutes.content_final?.trim());
    const content = approved ? minutes.content_final : minutes.viewer_can_edit ? minutes.content_draft : null;
    if (!content?.trim()) {
      return Response.json({ error: { message: approved || minutes.viewer_can_edit ? "لا يوجد نص محفوظ للمحضر بعد." : "تنزيل المحضر بصيغة Word متاح بعد اعتماده، أو لمن يحرر مسودته." } }, { status: 409 });
    }
    const html = minutesWordDocument({
      title: meeting.title_ar, council: meeting.governance_unit_name_ar ?? meeting.unit_name_ar ?? null,
      meetingNo: meeting.meeting_no ?? null, date: meeting.scheduled_date ?? null, content, draft: !approved,
    });
    const safeNumber = (meeting.meeting_no ?? meeting.id).replace(/[^A-Za-z0-9_-]/g, "-");
    return new Response(`\ufeff${html}`, { headers: {
      "Content-Type": "application/msword; charset=utf-8",
      "Content-Disposition": `attachment; filename="${safeNumber}-minutes.doc"; filename*=UTF-8''${encodeURIComponent(`محضر-${meeting.meeting_no ?? meeting.id}${approved ? "" : "-مسودة"}.doc`)}`,
      "Cache-Control": "private, no-store, no-cache, must-revalidate, max-age=0",
    } });
  } catch (error) {
    const safeError = safeAdminError(error, "تعذر إنشاء ملف المحضر بصيغة Word.", 500);
    return Response.json({ error: { code: safeError.code, message: safeError.message } }, { status: safeError.status });
  }
}
