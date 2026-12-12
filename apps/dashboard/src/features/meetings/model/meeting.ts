import type { MinutesDecision } from "./minutes-decisions";
import type { MeetingTopicContext } from "./live-meeting";
export type MeetingCapabilities = {
  can_manage?: boolean;
  can_manage_agenda?: boolean;
  can_schedule?: boolean;
  can_send_invitations?: boolean;
  can_view_invitation_delivery?: boolean;
  can_prepare_session?: boolean;
  can_start_session?: boolean;
  can_cancel?: boolean;
  can_archive?: boolean;
  /** A postponed meeting the viewer may resume, or why they cannot (null when it can). */
  can_resume_postponed?: boolean;
  resume_postponed_block?: string | null;
  can_edit?: boolean;
  can_edit_topic_instructions?: boolean;
  can_add_direct_topic?: boolean;
};

export type Meeting = {
  quorum_percentage?: number;
  governance_mode?: "governed" | "custom";
  id: string;
  meeting_no?: string | null;
  governance_unit_id?: string;
  title_ar: string;
  status: string;
  scheduled_date?: string;
  planned_window_start?: string | null;
  planned_window_end?: string | null;
  /** The day its council plan intended; it never moves with the meeting. */
  planned_date?: string | null;
  /** Why the meeting is held off its planned day, when it is. */
  schedule_exception_reason?: string | null;
  /** Set when the chair held the meeting without a full quorum, with the reason. */
  quorum_continuation?: { reason: string; authorized_at?: string | null } | null;
  /** False when the meeting's council is not active; its session cannot be opened. */
  council_active?: boolean;
  schedule_date_confirmed?: boolean;
  /** The session's number within its council's academic year. */
  session_sequence_no?: number | null;
  /** The first day of the academic year the session belongs to. */
  academic_year_start?: string | null;
  /** False when the name is generated from the session number. */
  title_is_custom?: boolean;
  start_time?: string;
  end_time?: string;
  location_type?: string;
  location_details?: string;
  unit_name_ar?: string;
  governance_unit_name_ar?: string;
  governance_unit_status?: "active" | "inactive" | "archived" | string | null;
  meeting_type_name_ar?: string;
  /** Regular (in the plan cycle) or extraordinary (an emergency meeting outside it). */
  meeting_kind?: MeetingKind;
  agenda_count?: number;
  agenda_item_count?: number;
  member_count?: number;
  updated_at?: string;
};

export type AgendaItem = {
  id: string;
  agenda_order: number;
  agenda_status?: string;
  voting_result?: string | null;
  discussion_notes?: string | null;
  discussion_instructions?: string | null;
  updated_at?: string;
  is_exception?: boolean;
  exception_reason?: string | null;
  requires_voting?: boolean;
  topic?: {
    id: string;
    title_ar: string;
    topic_no?: string;
    status?: string;
    priority?: string;
    category_name_ar?: string;
    submitted_by_name_ar?: string;
    is_direct?: boolean;
    /** Context already authorized through this meeting: description, route and closed prior decisions. */
    context?: MeetingTopicContext;
  };
};

export type MeetingDetail = Meeting & {
  title_en?: string | null;
  meeting_type_id?: string;
  meeting_kind?: MeetingKind;
  meeting_type_name_ar?: string;
  governance_unit_id?: string;
  capabilities?: MeetingCapabilities;
  agenda_items?: AgendaItem[];
  scheduled_suggestions?: ScheduledAgendaSuggestion[];
  submitted_suggestions?:{items:AgendaCandidate[];total:number;locked?:boolean}|null;
  invitation_summary?: MeetingInvitationSummary;
  cycle_available?: boolean;
  cycle_unavailable_reason?: string | null;
  /** The day the plan's next cycle begins; from then this meeting is no longer held. */
  next_cycle_start?: string | null;
};

export type MeetingInvitationSummary = {
  prepared: boolean;
  requested_count: number;
  pending_count: number;
  accepted_count: number;
  delivered_count: number;
  failed_count: number;
  prepared_at?: string | null;
};

export type ScheduledAgendaSuggestion = {
  occurrence_id?: string;
  reference_number?: string;
  period_key?: string;
  topic_type_version_id: string;
  title_ar: string;
  available_from: string;
  due_on: string;
  timing_status?: "due" | "overdue";
  required_attachment_count: number;
};

export type { SignatureStrokes } from "@/shared/ui/signature-pad";
import type { SignatureStrokes } from "@/shared/ui/signature-pad";
export type MinuteApproval = {
  id: string; name_ar?: string; approval_status: string; notes?: string | null; updated_at: string; user_id?: string;
  signed_at?: string | null; has_signature?: boolean; can_respond?: boolean; signature_strokes?: SignatureStrokes | null;
  /** The viewer may ask the council chair to return the minutes (signed or not, no request of theirs pending). */
  can_request_return?: boolean;
  /** This signature request is the viewer's own. */
  is_mine?: boolean;
};
export type MinuteReturnRequestStatus = "pending" | "accepted" | "rejected" | "superseded" | "cancelled";
/** A signer's reasoned request to return the minutes; the council chair accepts or rejects it. */
export type MinuteReturnRequest = {
  id: string; requested_by_user_id: string; requested_by_name_ar?: string | null; reason: string;
  status: MinuteReturnRequestStatus; decision_note?: string | null; decided_by_name_ar?: string | null;
  decided_at?: string | null; created_at: string; updated_at: string; is_mine?: boolean; can_decide?: boolean;
  /** The viewer filed this request and it is still pending, so they may cancel it. */
  can_cancel?: boolean;
};
/** What the chair's approval before all signatures needs, and what is met so far. */
export type MinutesEarlyApproval = {
  is_chair: boolean; can_approve: boolean; total: number; signed: number; needed: number;
  viewer_signed: boolean; rapporteur_signed: boolean; leaders_pending: number; pending_returns: number;
};
export type MeetingMinutes = {
  id?: string; content_draft?: string | null; content_final?: string | null; status: string;
  updated_at?: string; approved_at?: string | null; approvals?: MinuteApproval[]; viewer_can_edit?: boolean; final_content_hash?: string | null;
  /** The current text of each decision of the meeting; the minutes must carry each one to be submitted. */
  decisions?: MinutesDecision[];
  /** The viewer holds the council chair role and decides return requests. */
  viewer_can_decide_returns?: boolean;
  /** The viewer is the chair or rapporteur and the minutes are out for signature. */
  viewer_can_withdraw?: boolean;
  /** The chair and rapporteur may reword a decision while the minutes are prepared. */
  viewer_can_edit_decisions?: boolean;
  /** Versions withdrawn for editing; their signatures are kept with them. */
  withdrawn_versions?: number;
  /** Requests still under the chair's review, visible to every signer as a count. */
  pending_return_requests?: number;
  /** All requests for the chair and rapporteur; a member sees only their own. */
  return_requests?: MinuteReturnRequest[];
  /** Present while the minutes are out for signature. */
  early_approval?: MinutesEarlyApproval | null;
  /** How the minutes were approved: every attendee signed, or the council chair approved before all had signed. */
  approval_basis?: "all_signatures" | "chair_before_all_signatures";
  chair_approved_by_name_ar?: string | null; chair_approval_reason?: string | null;
  chair_approval_signed_count?: number | null; chair_approval_total_count?: number | null;
};
export type MeetingReadiness = { ready: boolean; checks: Array<{ code: string; label: string; complete: boolean; count?: number }> };
export type MeetingStartTiming = {
  meeting_id: string;
  meeting_no?: string | null;
  title_ar: string;
  scheduled_date: string;
  start_time?: string | null;
  end_time?: string | null;
  timezone: string;
  server_now: string;
  scheduled_start_at?: string | null;
  scheduled_end_at?: string | null;
  timing_status: "within_window" | "early" | "late" | "schedule_unavailable";
  requires_confirmation: boolean;
  difference_minutes: number;
  can_confirm_off_schedule: boolean;
};
export type MeetingTopicAttachment = {
  id: string; topic_id: string; file_name: string; file_url: string; mime_type: string; file_size_bytes?: number; description?: string | null; created_at?: string;
  /** The agenda item the file is discussed under, in this meeting. */
  agenda_item_id?: string;
  /** The member policy for this agenda item; false is the default (view inside Qarar only). */
  download_allowed?: boolean;
  /** Effective permission of the current viewer after applying contextual role and item policy. */
  viewer_download_allowed?: boolean;
  /** Only contextual council leadership may change the item policy. */
  viewer_can_manage_downloads?: boolean;
  /** The revision of that decision, sent back when council leadership changes it. */
  download_revision?: number;
};
export type AgendaCandidate = {
  discussion_instructions?: string | null;
  id: string;
  title_ar: string;
  topic_no?: string;
  priority?: string;
  status?: string;
  current_step?: string | null;
  responsibility?: string | null;
  source_meeting_no?: string | null;
  source_meeting_title_ar?: string | null;
  source_unit_name_ar?: string | null;
  source_decision_no?: string | null;
  source_decision_text?: string | null;
  source_decision_status?: string | null;
  source_minutes_status?: string | null;
  source_minutes_approved_at?: string | null;
};
/** A regular meeting belongs to the council's plan cycle; an extraordinary one is an emergency meeting outside it. */
export type MeetingKind = "regular" | "extraordinary";
export type MeetingReference = { id: string; name_ar: string; code?: string; status?: "active" | "inactive" | "archived" | string; kind?: MeetingKind };
export type MeetingFormOptions = { meeting_units?: MeetingReference[]; meeting_types?: MeetingReference[]; location_types?: string[] };

export const meetingStatusLabels: Record<string, string> = {
  draft: "مسودة", scheduled: "مجدولة", ready_to_start: "جاهزة للبدء",
  in_progress: "منعقدة", waiting_for_minutes: "بانتظار المحضر",
  waiting_for_approval: "بانتظار اعتماد المحضر", closed: "مكتملة",
  cancelled: "ملغاة", postponed: "مؤجلة", not_held: "لم يُنفذ", archived: "مكتملة · مؤرشفة",
};

/** The `Badge` tone of each status; the label always carries the meaning. */
export const meetingStatusTone: Record<string, "neutral" | "info" | "live" | "warning" | "success" | "danger"> = {
  draft: "neutral", scheduled: "info", ready_to_start: "info", in_progress: "live",
  waiting_for_minutes: "warning", waiting_for_approval: "warning",
  closed: "success", archived: "success", cancelled: "danger", postponed: "warning", not_held: "neutral",
};

export function isAgendaEditable(status?: string) {
  return status === "draft" || status === "scheduled";
}
