import path from "node:path";
import { Document, Font, Image, Page, Path, StyleSheet, Svg, Text, View } from "@react-pdf/renderer";
import type { MeetingDetail, MeetingMinutes, MinuteApproval, SignatureStrokes } from "../model/meeting";
import { parseMinutesContent, type MinutesBlock, type MinutesRun } from "./minutes-content";
import { AMENDMENT_KIND_LABELS, type AppliedMinutesAmendment } from "../model/minutes-amendments";

// Alexandria, the interface font, as two static instances. Noto Kufi Arabic is not shaped correctly
// by react-pdf: initial ghain and khah vanish, yeh loses its dots and marks drift (1 December 2026).
Font.register({
  family: "QararArabic",
  fonts: [
    { src: path.join(process.cwd(), "src/assets/fonts/Alexandria-Regular.ttf"), fontWeight: 400 },
    { src: path.join(process.cwd(), "src/assets/fonts/Alexandria-Bold.ttf"), fontWeight: 700 },
  ],
});
Font.registerHyphenationCallback((word) => [word]);

// The university letterhead is the page: its header and footer bands frame the text area.
const PAGE = { width: 595.28, height: 841.89 };
const c = { navy: "#0b3a6b", blue: "#0b63b6", ink: "#1b2a3b", muted: "#5d6f82", line: "#b9c8d8", soft: "#eaf1f8" };
// Every text style, inline pieces included, says it is right to left: react-pdf takes a paragraph's direction
// from its first piece of text and otherwise lays it out left to right, so in «الحيثيات: … كملف pdf.» the
// wrapped line ending in "pdf." opened with "pdf." instead.
const s = StyleSheet.create({
  page: { fontFamily: "QararArabic", fontSize: 10, color: c.ink, paddingTop: 132, paddingBottom: 128, paddingHorizontal: 48, direction: "rtl" },
  background: { position: "absolute", top: 0, left: 0, width: PAGE.width, height: PAGE.height },
  title: { direction: "rtl", marginTop: 4, marginBottom: 12, fontSize: 15, fontWeight: 700, color: c.navy, textAlign: "center", lineHeight: 1.6, paddingBottom: 6, borderBottomWidth: 1.5, borderBottomColor: c.blue },
  noticesHeading: { marginTop: 22, marginBottom: 8, paddingTop: 8, borderTopWidth: 1, borderTopColor: c.line },
  noticesHeadingText: { direction: "rtl", fontSize: 10.5, fontWeight: 700, color: "#7a4e00", textAlign: "right", lineHeight: 1.6 },
  notice: { marginBottom: 8, borderWidth: 1, borderColor: "#e0b45a", backgroundColor: "#fff8e8", paddingVertical: 5, paddingHorizontal: 8 },
  noticeText: { direction: "rtl", fontSize: 9, lineHeight: 1.7, color: "#5a3d06", textAlign: "right" },
  paragraph: { direction: "rtl", marginTop: 6, fontSize: 10, lineHeight: 1.9, textAlign: "right" },
  listItem: { flexDirection: "row-reverse", marginTop: 3, gap: 6 },
  bullet: { direction: "rtl", width: 8, fontSize: 10, lineHeight: 1.8, color: c.blue, textAlign: "center" },
  listText: { direction: "rtl", flex: 1, fontSize: 10, lineHeight: 1.8, textAlign: "right" },
  bold: { direction: "rtl", fontWeight: 700, color: c.navy },
  quote: { direction: "rtl", marginTop: 8, paddingVertical: 5, paddingHorizontal: 10, fontSize: 10, lineHeight: 1.85, textAlign: "right", color: c.muted, backgroundColor: c.soft, borderRightWidth: 3, borderRightColor: c.blue },
  rule: { marginTop: 10, marginBottom: 4, borderBottomWidth: 1, borderBottomColor: c.line },
  number: { direction: "rtl", width: 16, fontSize: 10, lineHeight: 1.8, color: c.navy, fontWeight: 700, textAlign: "center" },
  amendmentBox: { marginBottom: 12, borderWidth: 1, borderColor: c.blue, backgroundColor: c.soft, paddingVertical: 6, paddingHorizontal: 9 },
  amendmentTitle: { direction: "rtl", fontSize: 10, fontWeight: 700, color: c.navy, textAlign: "right", lineHeight: 1.6 },
  amendmentText: { direction: "rtl", marginTop: 2, fontSize: 8.5, lineHeight: 1.7, color: c.ink, textAlign: "right" },
  amendmentSigners: { flexDirection: "row-reverse", justifyContent: "space-around", marginTop: 4 },
  draftMark: { position: "absolute", top: 118, left: 48, fontSize: 8, color: "#7a4e00", borderWidth: 1, borderColor: "#e0b45a", backgroundColor: "#fff8e8", paddingVertical: 2, paddingHorizontal: 6 },
  tableHead: { flexDirection: "row-reverse", backgroundColor: c.navy, marginTop: 8 },
  th: { direction: "rtl", paddingVertical: 5, paddingHorizontal: 7, fontSize: 9, fontWeight: 700, color: "#ffffff", textAlign: "right" },
  tr: { flexDirection: "row-reverse", borderBottomWidth: 1, borderBottomColor: c.line, borderLeftWidth: 1, borderLeftColor: c.line, borderRightWidth: 1, borderRightColor: c.line },
  td: { direction: "rtl", paddingVertical: 4, paddingHorizontal: 7, fontSize: 9.5, lineHeight: 1.6, textAlign: "right" },
  h2: { direction: "rtl", marginTop: 2, marginBottom: 6, fontSize: 14, fontWeight: 700, color: c.navy, textAlign: "right", paddingBottom: 4, borderBottomWidth: 1.5, borderBottomColor: c.blue },
  h3: { direction: "rtl", marginTop: 14, marginBottom: 2, paddingVertical: 4, paddingHorizontal: 9, fontSize: 11.5, fontWeight: 700, color: c.navy, textAlign: "right", backgroundColor: c.soft, borderRightWidth: 4, borderRightColor: c.blue },
  topic: { direction: "rtl", marginTop: 28, paddingBottom: 3, fontSize: 10.5, fontWeight: 700, color: c.navy, textAlign: "right", borderBottomWidth: 1, borderBottomColor: c.line, lineHeight: 1.7 },
  labelled: { direction: "rtl", marginTop: 5, fontSize: 10, lineHeight: 1.85, textAlign: "right" },
  signHeading: { direction: "rtl", marginTop: 22, fontSize: 11, fontWeight: 700, color: c.navy, textAlign: "right" },
  signRow: { flexDirection: "row-reverse", justifyContent: "space-around", marginTop: 8, gap: 10 },
  signCell: { flex: 1, alignItems: "center", paddingTop: 4 },
  signName: { direction: "rtl", fontSize: 10, fontWeight: 700, textAlign: "center" },
  signDate: { direction: "rtl", marginTop: 2, fontSize: 7.5, color: c.muted, textAlign: "center" },
  code: { direction: "rtl", marginTop: 14, fontSize: 7, color: c.muted, textAlign: "left" },
  pageNumber: { position: "absolute", bottom: 112, left: 0, right: 0, fontSize: 8, color: c.muted, textAlign: "center" },
});

/** An official, printable record of the meeting on the university letterhead: the approved minutes text, then the signatures. */
export function MeetingMinutesDocument({ meeting, minutes, letterhead, draft = false, draftLabel = "معاينة مسودة غير معتمدة", amendments = [] }: { meeting: MeetingDetail; minutes: MeetingMinutes; letterhead: string;
  /** A preview of text still being written: marked on every page, with no signatures or approval lines. */ draft?: boolean;
  draftLabel?: string;
  /** Amendments applied after approval, stated on the first page with the chair's and rapporteur's signatures. */
  amendments?: AmendmentStatement[] }) {
  const blocks = parseMinutesContent(minutes.content_final ?? "");
  const approvals = minutes.approvals ?? [];
  const code = (minutes.final_content_hash ?? "").slice(0, 16).toUpperCase();

  return <Document title={`محضر ${meeting.title_ar}`} author="جامعة الرازي - نظام قرار" subject="محضر اجتماع معتمد" language="ar">
    <Page size="A4" style={s.page}>
      {/* eslint-disable-next-line jsx-a11y/alt-text -- React PDF Image does not expose an alt prop. */}
      <Image src={letterhead} style={s.background} fixed />
      {draft && <Text style={s.draftMark} fixed>{rtl(draftLabel)}</Text>}
      {amendments.length > 0 && <View style={s.amendmentBox} wrap={false}>
        <Text style={s.amendmentTitle}>{rtl(amendments.length === 1 ? "بيان تعديل المحضر" : "بيان تعديلات المحضر")}</Text>
        {amendments.map((amendment) => <View key={amendment.amendment_no}>
          <Text style={s.amendmentText}>{rtl(`التعديل ${amendment.amendment_no} (${AMENDMENT_KIND_LABELS[amendment.kind]})${amendment.applied_at ? ` بتاريخ ${formatDateTime(amendment.applied_at)}` : " — لم يُوقَّع بعد"}: ${amendment.reason}. عُدّل بتوجيه رئيس المجلس ومقرره، ولا يغيّر ما أقرّه المجلس.`)}</Text>
          <View style={s.amendmentSigners}>
            <AmendmentSigner role="رئيس المجلس" name={amendment.chair_name_ar} strokes={amendment.chair_signature_strokes} />
            <AmendmentSigner role="مقرر المجلس" name={amendment.rapporteur_name_ar} strokes={amendment.rapporteur_signature_strokes} />
          </View>
        </View>)}
      </View>}
      {blocks.map((block, index) => block.type === "table" ? <TableBlock key={index} block={block} /> : <View key={index} wrap={block.type === "notice" ? false : undefined}>
        {block.type === "notice" && blocks[index - 1]?.type !== "notice" && <View style={s.noticesHeading}><Text style={s.noticesHeadingText}>{rtl("تنبيهات على انعقاد الاجتماع")}</Text></View>}
        <Block block={block} />
      </View>)}

      {approvals.length > 0 && <View wrap={false}>
        <Text style={s.signHeading}>المصادقة والتوقيع</Text>
        <View style={s.signRow}>{approvals.map((approval) => <SignatureCell key={approval.id} approval={approval} approvedAt={minutes.approved_at} />)}</View>
      </View>}
      {minutes.approved_at && <Text style={[s.code, { textAlign: "right", marginTop: 8 }]}>اعتُمد المحضر في {formatDateTime(minutes.approved_at)}</Text>}
      {minutes.approval_basis === "chair_before_all_signatures" && <Text style={[s.code, { textAlign: "right" }]}>{rtl(`اعتمده رئيس المجلس${minutes.chair_approved_by_name_ar ? ` ${minutes.chair_approved_by_name_ar}` : ""} قبل اكتمال التوقيعات؛ وقّع عند الاعتماد ${minutes.chair_approval_signed_count ?? 0} من ${minutes.chair_approval_total_count ?? 0} من الحاضرين.`)}</Text>}
      {code && <Text style={[s.code, { textAlign: "right" }]}>{`رمز التحقق: ${code}`}</Text>}
      <Text style={s.pageNumber} fixed render={({ pageNumber, totalPages }) => `${pageNumber} / ${totalPages}`} />
    </Page>
  </Document>;
}

/**
 * Right-to-left marks on both sides: react-pdf takes a line's direction from its first strong character, so a line
 * that opens with a number ("1- م. أسامه") was laid out left to right with the number thrown to the end, and
 * trailing punctuation drifted to the start. The opening mark makes every line right to left.
 */
const rtl = (value: string) => `\u200F${value}\u200F`;

function columnWidths(block: Extract<MinutesBlock, { type: "table" }>) {
  const weights = block.header.map((_, column) => {
    const values = [block.header[column], ...block.rows.map((row) => row[column] ?? "")];
    if (values.every((value) => /^[\d٠-٩]*$/.test(value) || value.length <= 4)) return 0;
    return Math.min(40, Math.max(8, Math.round(values.reduce((sum, value) => sum + value.length, 0) / values.length)));
  });
  return weights.map((weight) => weight === 0 ? { width: 40 } : { flex: weight });
}

/** The points a size chosen in the editor (in screen pixels) takes on paper; 16px is the 10pt body. */
const points = (pixels: number) => Math.round(pixels * 0.625 * 10) / 10;
function runStyle(run: MinutesRun) {
  return {
    direction: "rtl" as const,
    ...(run.bold ? s.bold : {}),
    ...(run.color ? { color: run.color } : {}),
    ...(run.background ? { backgroundColor: run.background } : {}),
    ...(run.size ? { fontSize: points(run.size) } : {}),
    ...(run.underline || run.strike ? { textDecoration: run.underline && run.strike ? "underline line-through" as const : run.underline ? "underline" as const : "line-through" as const } : {}),
  };
}
/** Formatted text as nested runs, or the plain words when nothing was formatted. */
function inline(text: string, runs?: MinutesRun[]) {
  if (!runs?.length) return rtl(text);
  return runs.map((run, index) => <Text key={index} style={runStyle(run)}>{`${index === 0 ? "\u200F" : ""}${run.text}${index === runs.length - 1 ? "\u200F" : ""}`}</Text>);
}

/**
 * A table laid out row by row on the page, not inside one box: react-pdf does not break a box of rows across pages,
 * so a long table ran over the footer band and one that did not fit left the page above it empty. A row never splits,
 * the header row is never left alone at the foot of a page, and rows with no text (an empty row left in the editor)
 * are not printed.
 */
function TableBlock({ block }: { block: Extract<MinutesBlock, { type: "table" }> }) {
  const widths = columnWidths(block);
  const head = <View style={s.tableHead} wrap={false} minPresenceAhead={24}>{block.header.map((cell, column) => <Text key={column} style={[s.th, widths[column]]}>{rtl(cell)}</Text>)}</View>;
  return <>
    {head}
    {block.rows.filter((row) => row.some((cell) => cell.trim())).map((row, index) => <View key={index} style={s.tr} wrap={false}>{block.header.map((_, column) => <Text key={column} style={[s.td, widths[column]]}>{rtl(row[column] ?? "")}</Text>)}</View>)}
  </>;
}

function Block({ block }: { block: MinutesBlock }) {
  switch (block.type) {
    case "title": return <Text style={s.title}>{rtl(block.text)}</Text>;
    case "notice": return <View style={s.notice} wrap={false}><Text style={s.noticeText}>{rtl(block.text)}</Text></View>;
    case "paragraph": return <Text style={[s.paragraph, block.align ? { textAlign: block.align } : {}]}>{inline(block.text, block.runs)}</Text>;
    case "quote": return <Text style={s.quote}>{inline(block.text, block.runs)}</Text>;
    case "rule": return <View style={s.rule} />;
    case "heading": return block.level === 2
      ? <Text style={[s.h2, block.align ? { textAlign: block.align } : {}]} break={block.pageBreak} minPresenceAhead={60}>{rtl(block.text)}</Text>
      : <Text style={[s.h3, block.align ? { textAlign: block.align } : {}]} minPresenceAhead={80}>{rtl(block.text)}</Text>;
    case "labelled": return /^الموضوع/.test(block.label)
      ? <Text style={s.topic} minPresenceAhead={90}>{rtl(`${block.label}: ${block.text}`)}</Text>
      : <Text style={s.labelled}><Text style={s.bold}>{block.label}: </Text>{inline(block.text, block.runs)}</Text>;
    case "list": return <View>{block.items.map((item, index) => {
      const runs = block.runs?.[index];
      const split = runs ? null : /^([^:：]{1,16})[:：]\s*([\s\S]+)$/.exec(item);
      return <View key={index} style={s.listItem} wrap={false}>
        {block.ordered ? <Text style={s.number}>{`${index + 1}.`}</Text> : <Text style={s.bullet}>•</Text>}
        <Text style={s.listText}>{split ? <><Text style={s.bold}>{split[1]}: </Text>{rtl(split[2])}</> : inline(item, runs)}</Text>
      </View>;
    })}</View>;
    case "table": return <TableBlock block={block} />;
  }
}

/** An amendment as the first page states it; an unsigned one appears only in a preview. */
export type AmendmentStatement = Pick<AppliedMinutesAmendment, "amendment_no" | "kind" | "reason" | "chair_name_ar" | "chair_signature_strokes" | "rapporteur_name_ar" | "rapporteur_signature_strokes"> & { applied_at: string | null };

function AmendmentSigner({ role, name, strokes }: { role: string; name: string | null; strokes: SignatureStrokes | null }) {
  return <View style={{ alignItems: "center", flex: 1 }}>
    <Text style={[s.signDate, { direction: "rtl" }]}>{rtl(role)}</Text>
    <Text style={[s.signName, { fontSize: 8.5 }]}>{`\u200F${name ?? "—"}\u200F`}</Text>
    <View style={{ height: 30, justifyContent: "center", alignItems: "center" }}>{strokes?.length ? <SignatureMark strokes={strokes} width={100} height={28} /> : <Text style={{ direction: "rtl", fontSize: 7, color: c.muted }}>{rtl("لم يوقّع بعد")}</Text>}</View>
  </View>;
}

function SignatureCell({ approval, approvedAt }: { approval: MinuteApproval; approvedAt?: string | null }) {
  // The chair approved before this attendee signed: the cell says so instead of showing a signature.
  if (approval.approval_status !== "approved") return <View style={s.signCell}>
    <Text style={s.signName}>{`\u200F${approval.name_ar ?? ""}\u200F`}</Text>
    <View style={{ height: 50, justifyContent: "center", alignItems: "center" }}><Text style={{ direction: "rtl", fontSize: 8, color: c.muted }}>{rtl("لم يوقّع حتى تاريخ الاعتماد")}</Text></View>
    <Text style={s.signDate}>{" "}</Text>
  </View>;
  const late = Boolean(approvedAt && approval.signed_at && new Date(approval.signed_at).getTime() > new Date(approvedAt).getTime());
  return <View style={s.signCell}>
    <Text style={s.signName}>{`\u200F${approval.name_ar ?? ""}\u200F`}</Text>
    <View style={{ height: 50, justifyContent: "center", alignItems: "center" }}>{approval.signature_strokes?.length ? <SignatureMark strokes={approval.signature_strokes} /> : <Text style={{ direction: "rtl", fontSize: 7, color: c.muted }}>توقيع إلكتروني موثق</Text>}</View>
    <Text style={s.signDate}>{late ? rtl(`وقّع بعد الاعتماد: ${formatDateTime(approval.signed_at)}`) : `\u200F${formatDateTime(approval.signed_at)}`}</Text>
  </View>;
}

function SignatureMark({ strokes, width = 150, height = 45 }: { strokes: SignatureStrokes; width?: number; height?: number }) {
  const paths = fitSignature(strokes, width, height, 3);
  if (!paths.length) return <Text style={{ direction: "rtl", fontSize: 7, color: c.muted }}>توقيع إلكتروني موثق</Text>;
  return <Svg width={width} height={height} viewBox={`0 0 ${width} ${height}`}>{paths.map((points, index) => <Path key={index} d={points.map(([x, y], pointIndex) => `${pointIndex === 0 ? "M" : "L"} ${x.toFixed(2)} ${y.toFixed(2)}`).join(" ")} stroke={c.navy} strokeWidth={1.8} strokeLinecap="round" strokeLinejoin="round" fill="none" />)}</Svg>;
}
function fitSignature(strokes: SignatureStrokes, width: number, height: number, padding: number) {
  const drawable = strokes.filter((stroke) => stroke.length > 1);
  const points = drawable.flat();
  if (!points.length) return [];
  const canvasAspect = 2.5;
  const projected = points.map(([x, y]) => [x * canvasAspect, y] as [number, number]);
  const minX = Math.min(...projected.map(([x]) => x));
  const maxX = Math.max(...projected.map(([x]) => x));
  const minY = Math.min(...projected.map(([, y]) => y));
  const maxY = Math.max(...projected.map(([, y]) => y));
  const sourceWidth = Math.max(maxX - minX, 0.01);
  const sourceHeight = Math.max(maxY - minY, 0.01);
  const scale = Math.min((width - padding * 2) / sourceWidth, (height - padding * 2) / sourceHeight);
  const offsetX = (width - sourceWidth * scale) / 2;
  const offsetY = (height - sourceHeight * scale) / 2;
  let cursor = 0;
  return drawable.map((stroke) => stroke.map(() => {
    const [x, y] = projected[cursor++];
    return [(x - minX) * scale + offsetX, (y - minY) * scale + offsetY] as [number, number];
  }));
}
function formatDateTime(value?: string | null) { if (!value) return "غير محدد"; const date = new Date(value); return Number.isNaN(date.valueOf()) ? value : `${new Intl.DateTimeFormat("ar-SA-u-ca-gregory-nu-latn", { dateStyle: "long", timeZone: "Asia/Aden" }).format(date)} · ${new Intl.DateTimeFormat("ar-SA-u-ca-gregory-nu-latn", { hour: "numeric", minute: "2-digit", timeZone: "Asia/Aden" }).format(date)}`; }
