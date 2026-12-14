import { safeInstructionStyle } from "@/shared/content/instruction-markdown";

/** A stretch of text with the formatting the writer gave it in the editor. */
export type MinutesRun = { text: string; bold?: boolean; underline?: boolean; strike?: boolean; color?: string; background?: string; size?: number };
export type MinutesAlign = "right" | "left" | "center" | "justify";
/**
 * The minutes text (markdown with the editor's HTML tables) read into blocks the PDF can lay out.
 * `runs` is present only where the writer formatted part of the text; `text` is always the plain words.
 */
export type MinutesBlock =
  | { type: "title"; text: string }
  | { type: "heading"; level: 2 | 3; text: string; pageBreak?: boolean; align?: MinutesAlign }
  | { type: "notice"; text: string }
  | { type: "paragraph"; text: string; runs?: MinutesRun[]; align?: MinutesAlign }
  | { type: "quote"; text: string; runs?: MinutesRun[] }
  | { type: "rule" }
  | { type: "labelled"; label: string; text: string; runs?: MinutesRun[] }
  | { type: "list"; items: string[]; ordered?: boolean; runs?: (MinutesRun[] | undefined)[] }
  | { type: "table"; header: string[]; rows: string[][] };

const MONTHS = ["يناير", "فبراير", "مارس", "أبريل", "مايو", "يونيو", "يوليو", "أغسطس", "سبتمبر", "أكتوبر", "نوفمبر", "ديسمبر"];
const DAYS = ["الأحد", "الإثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"];
const ID = /\b(?:MTG|DEC|TSK|TOP|ACT|TASK)-\d{4}-\d+\b/;

function longDate(iso: string, withDay: boolean) {
  const [y, m, d] = iso.split("-").map(Number);
  const day = DAYS[new Date(Date.UTC(y, m - 1, d)).getUTCDay()];
  return `${withDay ? `يوم ${day} ` : ""}${d} ${MONTHS[m - 1]} ${y}م`;
}

/** Identifiers, ISO dates and seconds are system forms; the minutes read like the council's own. */
export function cleanMinutesText(value: string) {
  return value
    .replace(/\s*\((?:\s*(?:MTG|DEC|TSK|TOP|ACT|TASK)-\d{4}-\d+\s*[،,]?\s*)+\)/g, "")
    .replace(/(^|[^\d])(\d{4}-\d{2}-\d{2})(?!\d)/g, (_all, lead: string, iso: string) => `${lead}${longDate(iso, false)}`)
    .replace(/\b(\d{1,2}:\d{2}):00\b/g, "$1")
    .replace(/\s{2,}/g, " ")
    .replace(/\s+([.،؛:])/g, "$1")
    .trim();
}

function decode(value: string) {
  return value.replace(/<[^>]+>/g, " ").replace(/&nbsp;/g, " ").replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&#39;/g, "'");
}
function plain(value: string) {
  return cleanMinutesText(decode(value).replace(/\\([\s\S])/g, "$1").replace(/(\*\*|__)/g, "").replace(/(^|\s)_([^_]+)_(?=\s|$)/g, "$1$2").replace(/^\*([^*]+)\*$/, "$1"));
}

const entities = (value: string) => value.replace(/&nbsp;/g, " ").replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&#39;/g, "'");
const INLINE = /(\\[\s\S]|\*\*|__|~~|\[([^\]]+)\]\([^)\s]+\)|<\/?[a-z][^>]*>)/gi;
/**
 * The formatted stretches of one line of the minutes: bold, underline, strike, colour, highlight and size.
 * Returns nothing when the line carries no formatting, so plain text keeps its plain layout.
 */
export function minutesRuns(source: string): MinutesRun[] | undefined {
  const text = source.replace(/(^|\s)_([^_]+)_(?=\s|$)/g, "$1$2");
  const runs: MinutesRun[] = [];
  let bold = 0; let underline = 0; let strike = 0; let starBold = false; let tildeStrike = false;
  const spans: { color?: string; background?: string; size?: number }[] = [];
  const push = (raw: string) => {
    const value = entities(raw); if (!value) return;
    const span = Object.assign({}, ...spans) as { color?: string; background?: string; size?: number };
    const run: MinutesRun = { text: value, ...(bold > 0 || starBold ? { bold: true } : {}), ...(underline > 0 ? { underline: true } : {}), ...(strike > 0 || tildeStrike ? { strike: true } : {}),
      ...(span.color ? { color: span.color } : {}), ...(span.background ? { background: span.background } : {}), ...(span.size ? { size: span.size } : {}) };
    const last = runs[runs.length - 1];
    if (last && styleKey(last) === styleKey(run)) last.text += run.text; else runs.push(run);
  };
  let cursor = 0;
  for (const match of text.matchAll(INLINE)) {
    push(text.slice(cursor, match.index)); cursor = match.index + match[0].length;
    const token = match[0];
    if (token.startsWith("\\")) { push(token.slice(1)); continue; }
    if (token === "**" || token === "__") { starBold = !starBold; continue; }
    if (token === "~~") { tildeStrike = !tildeStrike; continue; }
    if (token.startsWith("[")) { push(match[2].replace(/\\([\s\S])/g, "$1").replace(/(\*\*|__|~~)/g, "")); continue; }
    const tag = /^<(\/?)([a-z0-9]+)/i.exec(token); if (!tag) continue;
    const closing = tag[1] === "/"; const name = tag[2].toLowerCase(); const step = closing ? -1 : 1;
    if (name === "strong" || name === "b") bold = Math.max(0, bold + step);
    else if (name === "u") underline = Math.max(0, underline + step);
    else if (name === "s" || name === "del") strike = Math.max(0, strike + step);
    else if (name === "span") {
      if (closing) spans.pop();
      else { const style = safeInstructionStyle(/style="([^"]*)"/i.exec(token)?.[1]); spans.push({ color: style.color, background: style.backgroundColor, size: style.fontSize ? Number.parseInt(style.fontSize, 10) : undefined }); }
    } else if (name === "br") push(" ");
  }
  push(text.slice(cursor));
  if (!runs.some((run) => styleKey(run) !== "")) return undefined;
  const cleaned = runs.map((run) => ({ ...run, text: cleanRun(run.text) })).filter((run) => run.text);
  if (cleaned.length) { cleaned[0].text = cleaned[0].text.replace(/^\s+/, ""); cleaned[cleaned.length - 1].text = cleaned[cleaned.length - 1].text.replace(/\s+$/, ""); }
  return cleaned.filter((run) => run.text).length ? cleaned.filter((run) => run.text) : undefined;
}
const styleKey = (run: MinutesRun) => [run.bold ? "b" : "", run.underline ? "u" : "", run.strike ? "s" : "", run.color ?? "", run.background ?? "", run.size ?? ""].join("|").replace(/^\|+$/, "");
/** cleanMinutesText for one stretch: the same rewrites, keeping the spaces that join it to its neighbours. */
function cleanRun(value: string) {
  const lead = /^\s/.test(value) ? " " : ""; const tail = /\s$/.test(value) ? " " : "";
  const core = cleanMinutesText(value);
  return core ? `${lead}${core}${tail}` : (lead || tail ? " " : "");
}
const withRuns = (source: string) => { const runs = minutesRuns(source); return runs ? { runs } : {}; };

function tableOf(html: string): Extract<MinutesBlock, { type: "table" }> | null {
  const rows = [...html.matchAll(/<tr[\s\S]*?<\/tr>/g)].map((row) => [...row[0].matchAll(/<(?:th|td)[\s\S]*?<\/(?:th|td)>/g)].map((cell) => plain(cell[0]).replace(/\s+/g, " ")));
  if (!rows.length) return null;
  return { type: "table", header: rows[0], rows: rows.slice(1) };
}
function markdownTable(lines: string[]): Extract<MinutesBlock, { type: "table" }> {
  const cells = (line: string) => line.replace(/^\||\|$/g, "").split("|").map((cell) => plain(cell));
  return { type: "table", header: cells(lines[0]), rows: lines.slice(2).map(cells) };
}

export function parseMinutesContent(raw: string): MinutesBlock[] {
  let text = raw.replace(/^qarar:markdown:v1\n/, "").replace(/\r\n/g, "\n");
  // An aligned paragraph or heading is stored as one HTML block; it is set aside before the text is read as markdown.
  const aligned: { tag: string; align: MinutesAlign; inner: string }[] = [];
  text = text.replace(/<(p|h[1-3]) style="text-align: ?(right|left|center|justify);?">([\s\S]*?)<\/\1>/g, (_all, tag: string, align: MinutesAlign, inner: string) => {
    aligned.push({ tag, align, inner }); return `\n\n@@ALIGNED${aligned.length - 1}@@\n\n`;
  });
  if (/<\/?(p|h[1-3]|ul|li)\b/.test(text) && !/^#{1,3}\s/m.test(text)) {
    text = text.replace(/<h1[^>]*>/g, "\n\n# ").replace(/<h2[^>]*>/g, "\n\n## ").replace(/<h3[^>]*>/g, "\n\n### ").replace(/<li[^>]*>/g, "\n- ").replace(/<\/(p|h[1-3]|ul|ol)>/g, "\n\n");
  }
  const tables: string[] = [];
  text = text.replace(/<table[\s\S]*?<\/table>/g, (match) => { tables.push(match); return `\n\n@@TABLE${tables.length - 1}@@\n\n`; });
  const blocks: MinutesBlock[] = [];
  let titled = false;
  for (const chunk of text.split(/\n{2,}/)) {
    const lines = chunk.split("\n").map((line) => line.trim()).filter(Boolean);
    if (!lines.length) continue;
    const marker = /^@@TABLE(\d+)@@$/.exec(lines[0]);
    if (marker) { const table = tableOf(tables[Number(marker[1])]); if (table) blocks.push(table); continue; }
    const alignedMarker = /^@@ALIGNED(\d+)@@$/.exec(lines[0]);
    if (alignedMarker) {
      const block = aligned[Number(alignedMarker[1])]; const value = plain(block.inner);
      if (!value) continue;
      if (block.tag === "h1") { if (!titled) { blocks.push({ type: "title", text: value }); titled = true; } }
      else if (block.tag === "p") blocks.push({ type: "paragraph", text: value, ...withRuns(block.inner), align: block.align });
      else blocks.push({ type: "heading", level: block.tag === "h2" ? 2 : 3, text: value, align: block.align, ...(/النتائج والقرارات/.test(value) ? { pageBreak: true } : {}) });
      continue;
    }
    if (lines.length === 1 && /^(?:[-*_]\s*){3,}$/.test(lines[0])) { blocks.push({ type: "rule" }); continue; }
    if (lines.every((line) => /^>\s?/.test(line))) {
      const source = lines.map((line) => line.replace(/^>\s?/, "")).join(" "); const value = plain(source);
      if (value) blocks.push({ type: "quote", text: value, ...withRuns(source) });
      continue;
    }
    if (lines.every((line) => /^\d+[.)]\s+/.test(line))) {
      const sources = lines.map((line) => line.replace(/^\d+[.)]\s+/, "")).filter((item) => plain(item));
      const runs = sources.map((item) => minutesRuns(item));
      if (sources.length) blocks.push({ type: "list", ordered: true, items: sources.map(plain), ...(runs.some(Boolean) ? { runs } : {}) });
      continue;
    }
    if (lines.length >= 2 && lines[0].startsWith("|") && /^\|?[\s:|-]+\|?$/.test(lines[1])) { blocks.push(markdownTable(lines)); continue; }
    if (lines.every((line) => /^[-•*]\s+/.test(line))) {
      const sources = lines.map((line) => line.replace(/^[-•*]\s+/, "").replace(/^\\?\[[ xX]\\?\]\s*/, "")).filter((source) => { const item = plain(source); return item && !ID.test(item) && !/^\*{0,2}رقم الاجتماع/.test(item) && !/^رقم الاجتماع/.test(item); });
      const items = sources.map(plain);
      // A "label: text" item keeps its own layout; any other formatting is carried as written.
      const runs = sources.map((source) => /^\*\*[^*]{1,16}[:：]\*\*\s/.test(source) && !/<|~~/.test(source) && (source.match(/\*\*/g)?.length ?? 0) === 2 ? undefined : minutesRuns(source));
      if (items.length) blocks.push({ type: "list", items, ...(runs.some(Boolean) ? { runs } : {}) });
      continue;
    }
    const joined = lines.join(" ");
    if (/رقم القرار في النظام/.test(joined) || /^[-•*]?\s*\*{0,2}رقم الاجتماع/.test(joined)) continue;
    const heading = /^(#{1,3})\s+(.*)$/.exec(joined);
    if (heading) {
      const value = plain(heading[2]);
      if (heading[1].length === 1) { if (!titled) { blocks.push({ type: "title", text: value }); titled = true; } continue; }
      blocks.push({ type: "heading", level: heading[1].length === 2 ? 2 : 3, text: value, ...(/النتائج والقرارات/.test(value) ? { pageBreak: true } : {}) });
      continue;
    }
    const labelled = /^\*\*([^*:：]+?)\s*[:：]\*\*\s*([\s\S]*)$/.exec(joined) ?? /^\*\*([^*]+?)\*\*\s*[:：]\s*([\s\S]*)$/.exec(joined);
    if (labelled) { blocks.push({ type: "labelled", label: plain(labelled[1]), text: plain(labelled[2]), ...withRuns(labelled[2]) }); continue; }
    const value = plain(joined);
    if (!value) continue;
    blocks.push(/^تنبيه\s*[:：]/.test(value) ? { type: "notice", text: value } : { type: "paragraph", text: value, ...withRuns(joined) });
  }
  // Notices (quorum, early or late start) close the minutes, above the signatures.
  return [...blocks.filter((block) => block.type !== "notice"), ...blocks.filter((block) => block.type === "notice")];
}
