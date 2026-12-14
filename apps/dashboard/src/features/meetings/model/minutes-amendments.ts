import type { SignatureStrokes } from "@/shared/ui/signature-pad";

/** Approved minutes rewritten for a spelling, wording or language error, signed by the council chair and rapporteur. */
export type MinutesAmendmentKind = "spelling" | "wording" | "language" | "return_note";
/** The kinds a chair or rapporteur opens; a return note is opened by the system when a higher council returns a topic. */
export const OPENABLE_AMENDMENT_KINDS = ["spelling", "wording", "language"] as const;
export const AMENDMENT_KIND_LABELS: Record<MinutesAmendmentKind, string> = { spelling: "إملائي", wording: "صياغي", language: "لغوي", return_note: "ملحوظة إعادة موضوع" };

export type AppliedMinutesAmendment = {
  id: string; amendment_no: number; kind: MinutesAmendmentKind; reason: string; applied_at: string;
  chair_name_ar: string | null; chair_signed_at: string | null; chair_signature_strokes: SignatureStrokes | null;
  rapporteur_name_ar: string | null; rapporteur_signed_at: string | null; rapporteur_signature_strokes: SignatureStrokes | null;
};

export type OpenMinutesAmendment = {
  id: string; amendment_no: number; kind: MinutesAmendmentKind; reason: string;
  status: "draft" | "awaiting_signatures"; content: string; content_before: string; updated_at: string;
  chair_name_ar: string | null; chair_signed_at: string | null; rapporteur_name_ar: string | null; rapporteur_signed_at: string | null;
  viewer_signed: boolean; viewer_slot_taken: boolean;
};

export type MinutesAmendments = {
  viewer_role: "chair" | "rapporteur" | null;
  viewer_can_amend: boolean;
  open: OpenMinutesAmendment | null;
  applied: AppliedMinutesAmendment[];
};

/** Accepts only the shape the server returns; anything else reads as no amendments. */
export function asMinutesAmendments(value: unknown): MinutesAmendments {
  const v = (value && typeof value === "object" ? value : {}) as Partial<MinutesAmendments>;
  return {
    viewer_role: v.viewer_role === "chair" || v.viewer_role === "rapporteur" ? v.viewer_role : null,
    viewer_can_amend: v.viewer_can_amend === true,
    open: v.open && typeof v.open === "object" && typeof (v.open as OpenMinutesAmendment).id === "string" ? v.open as OpenMinutesAmendment : null,
    applied: Array.isArray(v.applied) ? v.applied : [],
  };
}
