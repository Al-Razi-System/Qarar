/** A meeting decision as the minutes read returns it. */
export type MinutesDecision = { id: string; decision_no: string; agenda_item_id?: string | null; decision_text: string };

const MARKDOWN_PREFIX = "qarar:markdown:v1\n";

/**
 * The words of a minutes text without its markdown: the format prefix, escapes, bold marks and tags
 * removed and spaces collapsed. Mirrors qarar_minutes.plain_minutes_text so the screen and the server
 * agree on whether a decision is in the minutes, whatever the formatting.
 */
export function plainMinutesText(text: string) {
  const source = text.startsWith(MARKDOWN_PREFIX) ? text.slice(MARKDOWN_PREFIX.length) : text;
  return source.replace(/\\([\s\S])/g, "$1").replace(/(\*\*|__|<[^>]*>)/g, "").replace(/\s+/g, " ").trim();
}

/**
 * The decisions whose current text the minutes do not carry, in the order given.
 * Mirrors the server check in submit_meeting_minutes: the plain text of the minutes must contain
 * the plain text of each decision, or the minutes cannot be submitted.
 */
export function decisionsMissingFromMinutes(text: string, decisions: MinutesDecision[] | null | undefined) {
  const content = plainMinutesText(text);
  return (decisions ?? []).filter((decision) => !content.includes(plainMinutesText(decision.decision_text)));
}
