export type CouncilStatus = "inactive" | "active" | "archived";

export type CouncilHierarchyUnit = {
  id: string; parent_unit_id: string | null; name_ar: string; code: string;
  status: CouncilStatus; type_name_ar: string;
};
export type CouncilHierarchyCouncil = CouncilSummary & { scope_unit_id: string | null };
/** What the list shows on each council row, from one read for all of them. */
export type CouncilOverviewEntry = {
  chair_name_ar: string | null; member_count: number; has_plan: boolean; meetings_total: number;
  /** The plan's own state; absent when the council has no plan. Only an active plan generates meetings. */
  plan_status?: MeetingPlanStatus | null;
  next_meeting: { id: string; meeting_no?: string | null; status: string; date?: string | null; date_confirmed?: boolean } | null;
};
export type MeetingPlanStatus = "draft" | "active" | "paused" | "retired";
/** What a plan that is not active means for the council, said the same way on every screen. */
export const inactivePlanLabels: Record<Exclude<MeetingPlanStatus, "active">, string> = {
  draft: "الخطة غير مفعّلة",
  paused: "الخطة موقوفة",
  retired: "الخطة منتهية",
};
export type CouncilOverviewMap = Record<string, CouncilOverviewEntry>;
export type CouncilHierarchyData = { units: CouncilHierarchyUnit[]; councils: CouncilHierarchyCouncil[] };

export type ReferenceOption = {
  id: string;
  code: string;
  name_ar: string;
  name_en?: string | null;
};

export type CouncilSummary = {
  id: string;
  code: string;
  name_ar: string;
  name_en?: string | null;
  description?: string | null;
  status: CouncilStatus;
  level_no: number;
  parent_unit_id?: string | null;
  unit_type_id: string;
  governance_class_id?: string | null;
  minimum_active_members: number;
  allow_dual_leadership: boolean;
  unit_type_name_ar?: string;
  governance_class_name_ar?: string | null;
  updated_at: string;
};

export type CouncilDetail = CouncilSummary & {
  meeting_plan_unavailable?: boolean;
  can_create_meeting_plan?: boolean;
  meeting_plan?: { id: string; status?: MeetingPlanStatus; recurrence: string; monthly_week?: number | null; quorum_percentage?: number; first_meeting_date: string; ends_on: string | null; meeting_type_name_ar: string } | null;
  scope_unit_id?: string | null;
  scope_unit?: Pick<ReferenceOption, "id" | "code" | "name_ar"> | null;
  unit_type: ReferenceOption;
  parent_unit?: Pick<ReferenceOption, "id" | "code" | "name_ar"> | null;
  governance_class?: ReferenceOption | null;
};

export type CouncilTreeNode = Pick<CouncilSummary, "id" | "code" | "name_ar" | "status" | "level_no" | "parent_unit_id"> & {
  path_ids: string[];
  path_names: string[];
};

export type CouncilFormOptions = {
  council_types: ReferenceOption[];
  parent_units: ReferenceOption[];
  scope_units?: ReferenceOption[];
  governance_classes: ReferenceOption[];
  leadership_roles: string[];
  meeting_types?: ReferenceOption[];
};

export type UserOption = { id: string; full_name_ar: string; email: string; status?: string };
export type RoleOption = { id: string; code: string; name_ar: string; role_scope?: string };

export type CouncilMembership = {
  id: string; user_id: string; full_name_ar: string; full_name_en?: string | null;
  role_id: string; role_code: string; role_name_ar: string; membership_title?: string | null;
  membership_status: "active" | "ended"; start_date: string; end_date?: string | null;
  updated_at: string; is_effective: boolean;
};
export type CouncilMembershipResult = { items: CouncilMembership[]; total: number; limit: number; offset: number };
export type ReadinessIssue = { code: string; field: string; message: string; required?: number; actual?: number };
export type CouncilReadiness = {
  governance_unit_id: string; administratively_ready: boolean; errors: ReadinessIssue[]; warnings: ReadinessIssue[];
  active_member_count: number; minimum_active_members: number; chair_user_id?: string | null;
  rapporteur_user_id?: string | null; checked_at: string;
};

export type CouncilSearchResult = {
  items: CouncilSummary[];
  total: number;
  limit: number;
  offset: number;
};

export type CouncilFormValues = {
  nameAr: string;
  nameEn: string;
  description: string;
  unitTypeId: string;
  scopeUnitId: string;
  governanceClassId: string;
  minimumActiveMembers: number;
  allowDualLeadership: boolean;
  createMeetingPlan: boolean;
  meetingTypeId: string;
  recurrence: "weekly" | "monthly" | "quarterly" | "semiannual" | "annual";
  firstMeetingDate: string;
  planEndsOn: string;
  missedAfterDays: number;
  monthlyWeek?: number | null;
  /** The quorum every meeting of the plan starts with. */
  quorumPercentage: number;
  /** The plan ends on a date, or after a number of cycles. */
  planEndMode?: "date" | "count";
  occurrenceCount?: number;
};
