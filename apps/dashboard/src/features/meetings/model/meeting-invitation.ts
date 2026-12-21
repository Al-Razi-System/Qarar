import { meetingLocationLabel } from "./meeting-schedule";
import { BarcodeFormat, EncodeHintType, QRCodeWriter } from "@zxing/library";
import type { MeetingDetail } from "./meeting";

export type MeetingInvitationSnapshot = {
  meeting_id?: string;
  meeting_no?: string | null;
  title_ar: string;
  governance_unit_name_ar?: string | null;
  scheduled_date: string;
  start_time?: string | null;
  end_time?: string | null;
  location_type?: string | null;
  location_details?: string | null;
  recipient_name_ar?: string | null;
  agenda_titles?: Array<string | { title_ar?: string | null }>;
  meeting_url?: string | null;
};

export function meetingInvitationSnapshot(meeting: MeetingDetail, overrides: { startTime?: string; endTime?: string; meetingUrl?: string } = {}): MeetingInvitationSnapshot {
  return {
    meeting_id: meeting.id,
    meeting_no: meeting.meeting_no,
    title_ar: meeting.title_ar,
    governance_unit_name_ar: meeting.governance_unit_name_ar ?? meeting.unit_name_ar,
    scheduled_date: meeting.scheduled_date ?? "",
    start_time: overrides.startTime ?? meeting.start_time,
    end_time: overrides.endTime ?? meeting.end_time,
    location_type: meeting.location_type,
    location_details: meeting.location_details,
    agenda_titles: (meeting.agenda_items ?? []).map((item) => item.topic?.title_ar ?? "بند اجتماع"),
    meeting_url: overrides.meetingUrl,
  };
}

export function invitationAgenda(snapshot: MeetingInvitationSnapshot) {
  return (snapshot.agenda_titles ?? []).map((item) => typeof item === "string" ? item : item?.title_ar ?? "").filter(Boolean);
}

export function invitationLocation(snapshot: MeetingInvitationSnapshot) {
  return meetingLocationLabel(snapshot, "يحدد في نظام قرار");
}

export function invitationDate(value: string) {
  if (!value) return "غير محدد";
  return new Intl.DateTimeFormat("ar-YE-u-ca-gregory-nu-latn", { weekday: "long", day: "numeric", month: "long", year: "numeric", timeZone: "Asia/Aden" }).format(new Date(`${value}T12:00:00Z`));
}

export function invitationTime(snapshot: MeetingInvitationSnapshot) {
  const value = (time?: string | null) => time?.slice(0, 5) || null;
  return [value(snapshot.start_time), value(snapshot.end_time)].filter(Boolean).join(" – ") || "غير محدد";
}

export function invitationQrSvg(url?: string | null) {
  if (!url) return null;
  const hints = new Map(); hints.set(EncodeHintType.MARGIN, 1);
  const matrix = new QRCodeWriter().encode(url, BarcodeFormat.QR_CODE, 188, 188, hints);
  const modules: string[] = [];
  for (let y = 0; y < matrix.getHeight(); y += 1) for (let x = 0; x < matrix.getWidth(); x += 1) if (matrix.get(x, y)) modules.push(`M${x} ${y}h1v1h-1z`);
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${matrix.getWidth()} ${matrix.getHeight()}" width="188" height="188"><rect width="100%" height="100%" fill="#fff"/><path d="${modules.join("")}" fill="#082d59"/></svg>`;
}

export function invitationQrDataUri(url?: string | null) {
  const svg = invitationQrSvg(url);
  return svg ? `data:image/svg+xml;base64,${Buffer.from(svg).toString("base64")}` : null;
}

// resvg lays a mixed line out left to right, so "اجتماع Playwright الشامل" came
// out as "الشامل Playwright اجتماع". An explicit right-to-left embedding keeps
// the words in reading order.
function rtl(value: unknown) {
  return `\u202B${escapeXml(value)}\u202C`;
}

function escapeXml(value: unknown) {
  return String(value ?? "").replace(/[&<>"']/g, (character) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&apos;" })[character]!);
}

/** Breaks text into at most `max` lines of about `length` characters; text that does not fit ends in «…», never silently. */
function lines(value: string, length = 48, max = 2) {
  const words = value.trim().split(/\s+/).filter(Boolean); const result: string[] = []; let line = ""; let used = 0;
  for (const word of words) {
    const next = `${line} ${word}`.trim();
    if (next.length > length && line) {
      if (result.length === max - 1) break;
      result.push(line); line = word;
    } else line = next;
    used += 1;
  }
  if (line) result.push(line);
  if (used < words.length && result.length) result[result.length - 1] = `${result[result.length - 1]}…`;
  return result;
}

const NAVY = "#082d59"; const BLUE = "#0877d6"; const ORANGE = "#f58220"; const INK = "#172a42"; const MUTED = "#5f7389"; const LINE = "#d9e5ef"; const TINT = "#f3f8fc";
const W = 1080; const RIGHT = 992; const LEFT = 88; const AGENDA_LIMIT = 12;

/** A right-aligned Arabic text line; `attrs` carries extra marker attributes used by tests. */
function text(x: number, y: number, value: string, size: number, fill: string, options: { weight?: number; anchor?: "start" | "middle" | "end"; attrs?: string; ltr?: boolean } = {}) {
  const content = options.ltr ? escapeXml(value) : rtl(value);
  return `<text x="${x}" y="${y}" text-anchor="${options.anchor ?? "end"}" direction="${options.ltr ? "ltr" : "rtl"}" font-family="QararArabic" font-size="${size}"${options.weight ? ` font-weight="${options.weight}"` : ""} fill="${fill}"${options.attrs ? ` ${options.attrs}` : ""}>${content}</text>`;
}

function agendaCountLabel(count: number) {
  if (count === 1) return "بند واحد";
  if (count === 2) return "بندان";
  if (count <= 10) return `${count} بنود`;
  return `${count} بنداً`;
}

/**
 * The official invitation sent to members (WhatsApp image, PDF): a formal letter on the university's letterhead.
 * Its height follows the agenda — every item up to twelve is listed in full, the rest are counted — so nothing is
 * cut off and the footer never overlaps the list.
 */
export function renderMeetingInvitationSvg(snapshot: MeetingInvitationSnapshot, logoDataUri: string, qrDataUri?: string | null) {
  const allAgenda = invitationAgenda(snapshot);
  const agenda = allAgenda.slice(0, AGENDA_LIMIT);
  const hidden = allAgenda.length - agenda.length;
  const qr = qrDataUri === undefined ? invitationQrDataUri(snapshot.meeting_url) : qrDataUri;
  const council = snapshot.governance_unit_name_ar?.trim() || "مجلس الجامعة";
  const parts: string[] = [];
  let y = 0;

  // Letterhead.
  parts.push(`<rect width="${W}" height="14" fill="${NAVY}"/><rect x="${W - 320}" y="14" width="320" height="6" fill="${ORANGE}"/>`);
  parts.push(`<image href="${logoDataUri}" x="${RIGHT - 112}" y="54" width="112" height="128" preserveAspectRatio="xMidYMid meet"/>`);
  parts.push(text(RIGHT - 132, 104, "جامعة الرازي", 34, NAVY, { weight: 700 }));
  parts.push(`<text x="${RIGHT - 132}" y="136" text-anchor="end" font-family="QararArabic" font-size="15" letter-spacing="3" fill="${MUTED}">AL-RAZI UNIVERSITY</text>`);
  parts.push(text(RIGHT - 132, 168, council, 21, ORANGE, { weight: 700 }));
  parts.push(`<rect x="${LEFT}" y="70" width="250" height="96" rx="18" fill="${TINT}" stroke="${LINE}"/>`);
  parts.push(text(LEFT + 125, 108, "دعوة رسمية", 24, BLUE, { weight: 700, anchor: "middle" }));
  parts.push(text(LEFT + 125, 145, `المرجع: ${snapshot.meeting_no ?? snapshot.meeting_id ?? "—"}`, 16, MUTED, { anchor: "middle" }));
  parts.push(`<line x1="${LEFT}" y1="210" x2="${RIGHT}" y2="210" stroke="${NAVY}" stroke-width="2"/><line x1="${LEFT}" y1="216" x2="${RIGHT}" y2="216" stroke="${LINE}"/>`);
  y = 272;

  // Subject.
  parts.push(text(W / 2, y, "دعوة لحضور اجتماع", 22, BLUE, { weight: 700, anchor: "middle" }));
  y += 54;
  for (const line of lines(snapshot.title_ar, 40, 3)) { parts.push(text(W / 2, y, line, 36, NAVY, { weight: 700, anchor: "middle" })); y += 52; }
  y += 22;

  // Salutation and body.
  const addressee = snapshot.recipient_name_ar?.trim() ? `سعادة/ ${snapshot.recipient_name_ar.trim()}   المحترم/ة` : `السادة أعضاء ${council} المحترمون`;
  parts.push(text(RIGHT, y, addressee, 25, INK, { weight: 700 })); y += 44;
  parts.push(text(RIGHT, y, "تحية طيبة وبعد،", 22, INK)); y += 42;
  for (const line of lines(`يسرّنا دعوتكم لحضور اجتماع ${council} وفق البيانات المبيّنة أدناه، راجين التكرم بالحضور في الموعد المحدد وتأكيد حضوركم عبر نظام قرار.`, 66, 3)) {
    parts.push(text(RIGHT, y, line, 22, MUTED)); y += 38;
  }
  y += 22;

  // Day, time, place.
  // The place usually needs the most room, the time the least.
  const widths = [300, 212, RIGHT - LEFT - 32 - 300 - 212];
  const place = lines(invitationLocation(snapshot), 24, 3);
  const cardH = place.length > 2 ? 168 : 138;
  // The time is digits only: written left to right, so "10:00 – 12:00" reads from the start to the end.
  const cards: Array<{ label: string; values: string[]; marker?: string; ltr?: boolean }> = [
    { label: "اليوم والتاريخ", values: [invitationDate(snapshot.scheduled_date)] },
    { label: "الوقت", values: [invitationTime(snapshot)], ltr: invitationTime(snapshot) !== "غير محدد" },
    { label: "المكان", values: place, marker: "data-place-line" },
  ];
  let right = RIGHT;
  cards.forEach((card, index) => {
    const cardW = widths[index]; const centre = right - cardW / 2;
    parts.push(`<rect x="${right - cardW}" y="${y}" width="${cardW}" height="${cardH}" rx="20" fill="${index === 0 ? NAVY : TINT}" stroke="${index === 0 ? NAVY : LINE}"/>`);
    parts.push(text(centre, y + 40, card.label, 17, index === 0 ? "#9fc9ec" : MUTED, { anchor: "middle" }));
    const size = card.values.length > 1 || card.values[0].length > 20 ? 21 : 24;
    const first = card.values.length > 1 ? y + 78 : y + 92;
    card.values.forEach((value, line) => parts.push(text(centre, first + line * 31, value, size, index === 0 ? "#ffffff" : NAVY,
      { weight: 700, anchor: "middle", ltr: card.ltr, attrs: card.marker ? `${card.marker}="${line}"` : undefined })));
    right -= cardW + 16;
  });
  y += cardH + 56;

  // Agenda.
  parts.push(text(RIGHT, y, allAgenda.length ? `جدول الأعمال (${agendaCountLabel(allAgenda.length)})` : "جدول الأعمال", 27, NAVY, { weight: 700 }));
  parts.push(`<rect x="${RIGHT - 64}" y="${y + 14}" width="64" height="4" rx="2" fill="${ORANGE}"/>`);
  y += 40;
  if (!agenda.length) {
    parts.push(text(RIGHT, y + 30, "يُعرض جدول الأعمال في نظام قرار", 21, MUTED)); y += 56;
  }
  agenda.forEach((title, index) => {
    const rowLines = lines(title, 62, 2);
    const h = rowLines.length > 1 ? 92 : 60;
    parts.push(`<g data-part="agenda-row" transform="translate(0 ${y})"><rect x="${LEFT}" y="0" width="${RIGHT - LEFT}" height="${h}" rx="14" fill="${index % 2 ? "#ffffff" : TINT}" stroke="${LINE}"/>`
      + `<circle cx="${RIGHT - 34}" cy="${h / 2}" r="18" fill="${BLUE}"/><text x="${RIGHT - 34}" y="${h / 2 + 7}" text-anchor="middle" font-family="QararArabic" font-size="18" font-weight="700" fill="#fff">${index + 1}</text>`
      + rowLines.map((line, lineIndex) => text(RIGHT - 68, (rowLines.length > 1 ? 37 : 38) + lineIndex * 32, line, 21, INK, { weight: 600, attrs: `data-agenda-line="${lineIndex}"` })).join("")
      + `</g>`);
    y += h + 10;
  });
  if (hidden > 0) { parts.push(text(RIGHT, y + 28, `و${hidden} ${hidden <= 10 ? "بنود" : "بنداً"} أخرى تُعرض كاملة في نظام قرار`, 20, BLUE, { weight: 700 })); y += 48; }
  parts.push(`<g data-part="agenda-end" transform="translate(0 ${y})"></g>`);
  y += 36;

  // Closing and QR.
  const footerTop = y;
  parts.push(`<g data-part="footer" transform="translate(0 ${footerTop})"><line x1="${LEFT}" y1="0" x2="${RIGHT}" y2="0" stroke="${LINE}"/></g>`);
  parts.push(text(RIGHT, footerTop + 64, "وتفضلوا بقبول خالص التحية والتقدير،", 22, INK));
  parts.push(text(RIGHT, footerTop + 124, `أمانة ${council}`, 24, NAVY, { weight: 700 }));
  if (qr) {
    parts.push(`<rect x="${LEFT}" y="${footerTop + 28}" width="176" height="176" rx="16" fill="#fff" stroke="${LINE}"/><image href="${qr}" x="${LEFT + 10}" y="${footerTop + 38}" width="156" height="156"/>`);
    parts.push(text(LEFT + 88, footerTop + 230, "امسح الرمز لعرض الاجتماع", 15, MUTED, { anchor: "middle" }));
  }
  y = footerTop + (qr ? 262 : 186);

  // Bottom band.
  parts.push(`<rect x="0" y="${y}" width="${W}" height="58" fill="${NAVY}"/>`);
  parts.push(text(W / 2, y + 37, "نظام قرار لإدارة المجالس – جامعة الرازي", 17, "#ffffff", { anchor: "middle" }));
  const height = Math.max(1350, y + 58);
  if (height > y + 58) parts.splice(parts.length - 2, 2,
    `<rect x="0" y="${height - 58}" width="${W}" height="58" fill="${NAVY}"/>`,
    text(W / 2, height - 21, "نظام قرار لإدارة المجالس – جامعة الرازي", 17, "#ffffff", { anchor: "middle" }));

  return `<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${height}" viewBox="0 0 ${W} ${height}"><rect width="${W}" height="${height}" fill="#fff"/>${parts.join("")}</svg>`;
}
