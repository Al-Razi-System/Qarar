/** A meeting decision as the minutes read returns it. */
export type MinutesDecision = {
  id: string; decision_no: string; agenda_item_id?: string | null; decision_text: string;
  /** The version token update_meeting_decision_text needs. */
  updated_at?: string;
};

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

const DECISION_LABEL = /\*\*القرار \(\d+(?:-\d+)?\):\*\*/g;
// A generated assignment line ("- تكليف: ... المكلَّف: ...") follows the decision but is not part of it.
const ASSIGNMENT_LINE = /^\s*-\s+تكليف:.*المكلَّف:/;

/** A minutes decision block as decision text: markdown marks removed, list items as "- ", blank lines dropped. */
function decisionTextOf(block: string) {
  const lines: string[] = [];
  for (const raw of block.split("\n")) {
    if (ASSIGNMENT_LINE.test(raw)) break;
    const line = raw.replace(/\\([\s\S])/g, "$1").replace(/(\*\*|__|<[^>]*>)/g, "").replace(/^\s*-\s+/, "- ").replace(/[ \t]+/g, " ").trim();
    if (line) lines.push(line);
  }
  return lines.join("\n");
}

/** Each "القرار (n):" block (or "القرار (n-k):" when the topic has several) of the minutes, up to the next labelled paragraph, heading or assignment line. */
function minutesDecisionBlocks(text: string) {
  const source = text.startsWith(MARKDOWN_PREFIX) ? text.slice(MARKDOWN_PREFIX.length) : text;
  const starts = [...source.matchAll(DECISION_LABEL)];
  return starts.map((match) => {
    const from = (match.index ?? 0) + match[0].length;
    const rest = source.slice(from);
    const end = rest.search(/\n\s*\n(\*\*|#|هذا وقد أنهى)/);
    return decisionTextOf(end === -1 ? rest : rest.slice(0, end));
  }).filter(Boolean);
}

function commonPrefix(a: string, b: string) {
  let i = 0;
  while (i < a.length && i < b.length && a[i] === b[i]) i++;
  return i;
}

/**
 * How the minutes word a decision whose record text they no longer carry: the decision block that starts most
 * like the recorded text, as plain decision text. Null when no block resembles it, so the rapporteur writes it.
 * Wording that is already another decision's text is never offered: one topic may hold several that start alike.
 * The returned wording is always found in the minutes, so adopting it clears decisionsMissingFromMinutes.
 */
export function minutesWordingFor(text: string, decision: MinutesDecision, decisions: MinutesDecision[] = []) {
  const recorded = plainMinutesText(decision.decision_text);
  const content = plainMinutesText(text);
  const taken = new Set(decisions.filter((other) => other.id !== decision.id).map((other) => plainMinutesText(other.decision_text)));
  let best: { wording: string; score: number } | null = null;
  for (const wording of minutesDecisionBlocks(text)) {
    if (taken.has(plainMinutesText(wording))) continue;
    const score = commonPrefix(plainMinutesText(wording), recorded);
    if (score >= 12 && (!best || score > best.score) && content.includes(plainMinutesText(wording))) best = { wording, score };
  }
  return best?.wording ?? null;
}
