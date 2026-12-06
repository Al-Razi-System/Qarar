/** The minutes text (markdown with the editor's HTML tables) read into blocks the PDF can lay out. */
export type MinutesBlock =
  | { type: "title"; text: string }
  | { type: "heading"; level: 2 | 3; text: string; pageBreak?: boolean }
  | { type: "notice"; text: string }
  | { type: "paragraph"; text: string }
  | { type: "labelled"; label: string; text: string }
  | { type: "list"; items: string[] }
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
    if (lines.length >= 2 && lines[0].startsWith("|") && /^\|?[\s:|-]+\|?$/.test(lines[1])) { blocks.push(markdownTable(lines)); continue; }
    if (lines.every((line) => /^[-•*]\s+/.test(line))) {
      const items = lines.map((line) => plain(line.replace(/^[-•*]\s+/, ""))).filter((item) => item && !ID.test(item) && !/^\*{0,2}رقم الاجتماع/.test(item) && !/^رقم الاجتماع/.test(item));
      if (items.length) blocks.push({ type: "list", items });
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
    if (labelled) { blocks.push({ type: "labelled", label: plain(labelled[1]), text: plain(labelled[2]) }); continue; }
    const value = plain(joined);
    if (!value) continue;
    blocks.push(/^تنبيه\s*[:：]/.test(value) ? { type: "notice", text: value } : { type: "paragraph", text: value });
  }
  // Notices (quorum, early or late start) close the minutes, above the signatures.
  return [...blocks.filter((block) => block.type !== "notice"), ...blocks.filter((block) => block.type === "notice")];
}
