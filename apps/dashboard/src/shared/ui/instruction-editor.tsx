"use client";

import { useEffect, useId, useRef, useState, type ComponentType, type ReactNode } from "react";
import { EditorContent, useEditor } from "@tiptap/react";
import { Extension } from "@tiptap/core";
import StarterKit from "@tiptap/starter-kit";
import { TextStyleKit } from "@tiptap/extension-text-style";
import { TableKit } from "@tiptap/extension-table";
import { TaskItem, TaskList } from "@tiptap/extension-list";
import { AlignCenter, AlignJustify, AlignLeft, AlignRight, Baseline, BetweenHorizontalEnd, BetweenHorizontalStart, BetweenVerticalEnd, BetweenVerticalStart, Bold, Check, Code, Code2, Eraser, Eye, Highlighter, Italic, Link2, List, ListChecks, ListOrdered, Maximize2, Minimize2, Minus, PanelTop, Pencil, Quote, Redo2, SquareCode, Strikethrough, Table2, Trash2, Underline, Undo2, Unlink, Upload, X } from "lucide-react";
import { InstructionContent } from "@/shared/content/instruction-content";
import { encodeInstruction, instructionHtml, instructionSource, INSTRUCTION_SOURCE_LIMIT } from "@/shared/content/instruction-markdown";
import { serializeInstruction } from "@/shared/content/instruction-serialization";
import contentStyles from "@/shared/content/instruction-content.module.css";
import styles from "./instruction-editor.module.css";

const ALIGNMENTS = ["right", "center", "left", "justify"] as const;
type Alignment = typeof ALIGNMENTS[number];
/** Paragraph and heading alignment, stored as a text-align style the reader also accepts. */
const TextAlign = Extension.create({
  name: "textAlign",
  addGlobalAttributes() {
    return [{ types: ["paragraph", "heading"], attributes: { textAlign: {
      default: null,
      parseHTML: (element: HTMLElement) => (ALIGNMENTS as readonly string[]).includes(element.style.textAlign) ? element.style.textAlign : null,
      renderHTML: (attributes: { textAlign?: string | null }) => attributes.textAlign ? { style: `text-align: ${attributes.textAlign}` } : {},
    } } }];
  },
});
/** Colours the writer may give to text; they are document content, not interface colours. */
const TEXT_COLORS = [["#111827", "أسود"], ["#475569", "رمادي"], ["#b91c1c", "أحمر"], ["#c2410c", "برتقالي"], ["#a16207", "ذهبي"], ["#15803d", "أخضر"], ["#0074b8", "أزرق قرار"], ["#1d4ed8", "أزرق"], ["#7e22ce", "بنفسجي"], ["#be185d", "وردي"]] as const;
const HIGHLIGHT_COLORS = [["#fef08a", "أصفر"], ["#bbf7d0", "أخضر"], ["#bfdbfe", "أزرق"], ["#fbcfe8", "وردي"], ["#fed7aa", "برتقالي"], ["#e5e7eb", "رمادي"]] as const;

const extensions = [StarterKit.configure({ link: { openOnClick: false }, heading: { levels: [1, 2, 3] } }),
  TextStyleKit.configure({ fontFamily: false, lineHeight: false }),
  TableKit.configure({ table: { resizable: false } }), TaskList, TaskItem.configure({ nested: true }), TextAlign];
type Panel = "color" | "highlight" | "link" | null;
type ToolSpec = { label: string; icon: ComponentType<{ size?: number }>; run: () => void; active?: boolean; disabled?: boolean };
type Mode = "editor" | "markdown" | "preview";

export function InstructionEditor({ label, value, onChange, hint, optional = true, limit = INSTRUCTION_SOURCE_LIMIT, tall = false, tables = false, placeholder, document: asDocument = false, preview, previewLabel = "عرض" }: {
  label: string; value: string; onChange: (value: string) => void; hint: string;
  /** Show the "optional" mark beside the title (default). */ optional?: boolean;
  /** The longest source text the field accepts. */ limit?: number;
  /** A taller writing canvas, for long documents such as minutes. */ tall?: boolean;
  /** Show the table controls. */ tables?: boolean;
  placeholder?: string;
  /** A long official document: a ribbon of labelled tool groups above a page, as in a word processor. */
  document?: boolean;
  /** Replaces the preview tab's content, such as the printed file. */
  preview?: ReactNode;
  previewLabel?: string;
}) {
  const id = useId(); const fileInput = useRef<HTMLInputElement>(null);
  const lastValue = useRef(value); const importing = useRef(false);
  const [mode, setMode] = useState<Mode>("editor"); const [error, setError] = useState("");
  const [importPending, setImportPending] = useState(false);
  const [panel, setPanel] = useState<Panel>(null); const [link, setLink] = useState(""); const [full, setFull] = useState(false);
  useEffect(() => {
    if (!full) return;
    const previous = document.body.style.overflow; document.body.style.overflow = "hidden";
    const onKey = (event: KeyboardEvent) => { if (event.key === "Escape") setFull(false); };
    document.addEventListener("keydown", onKey);
    return () => { document.body.style.overflow = previous; document.removeEventListener("keydown", onKey); };
  }, [full]);
  function changed(next: string) { lastValue.current = next; onChange(next); }
  const editor = useEditor({ extensions, immediatelyRender: false, shouldRerenderOnTransaction: true,
    content: instructionHtml(value),
    editorProps: { attributes: { role: "textbox", "aria-label": label, "aria-multiline": "true", dir: "auto", class: contentStyles.content } },
    onUpdate: ({ editor: instance }) => changed(instance.isEmpty ? "" : serializeInstruction(instance.getHTML())),
  });
  useEffect(() => {
    if (!editor || (mode === "editor" && lastValue.current === value)) return;
    editor.commands.setContent(instructionHtml(value), { emitUpdate: false }); lastValue.current = value;
  }, [editor, value, mode]);
  async function importFile(file?: File) {
    if (!file || importing.current) return;
    importing.current = true; setImportPending(true); setError("");
    try {
      if (!/\.md$/i.test(file.name) || file.size > 40000) throw new Error("اختر ملف .md نصيًا، بحجم لا يتجاوز 40 كيلوبايت.");
      const source = await file.text();
      if (source.includes("\0") || source.length > limit) throw new Error("الملف غير نصي أو يتجاوز الحد المتاح للنص.");
      const next = encodeInstruction(source); changed(next); editor?.commands.setContent(instructionHtml(next), { emitUpdate: false }); setMode("markdown");
    } catch (reason) {
      const validationMessages = ["اختر ملف .md نصيًا، بحجم لا يتجاوز 40 كيلوبايت.", "الملف غير نصي أو يتجاوز الحد المتاح للنص."];
      setError(reason instanceof Error && validationMessages.includes(reason.message) ? reason.message : "تعذر قراءة الملف؛ النص السابق محفوظ.");
    }
    finally { importing.current = false; setImportPending(false); if (fileInput.current) fileInput.current.value = ""; }
  }
  const chain = () => editor?.chain().focus();
  const align = (value: Alignment) => { const active = editor?.isActive({ textAlign: value }); const next = active ? null : value; chain()?.updateAttributes("paragraph", { textAlign: next }).updateAttributes("heading", { textAlign: next }).run(); };
  function openLink() { setLink(String(editor?.getAttributes("link").href ?? "")); setPanel(panel === "link" ? null : "link"); }
  function applyLink() {
    const raw = link.trim(); if (!raw) { chain()?.extendMarkRange("link").unsetLink().run(); setPanel(null); return; }
    const href = /^(https?:\/\/|mailto:)/i.test(raw) ? raw : `https://${raw}`;
    if (!/^(https?:\/\/[^\s]+\.[^\s]+|mailto:[^\s@]+@[^\s@]+)$/i.test(href)) { setError("اكتب رابطاً صحيحاً يبدأ بـ https:// أو بريداً إلكترونياً."); return; }
    setError(""); chain()?.extendMarkRange("link").setLink({ href }).run(); setPanel(null);
  }
  const groups: { name: string; tools: ToolSpec[] }[] = [
    { name: "التراجع", tools: [
      { label: "تراجع (Ctrl+Z)", icon: Undo2, disabled: !editor?.can().undo(), run: () => chain()?.undo().run() },
      { label: "إعادة (Ctrl+Y)", icon: Redo2, disabled: !editor?.can().redo(), run: () => chain()?.redo().run() }] },
    { name: "الخط", tools: [
      { label: "عريض (Ctrl+B)", icon: Bold, active: editor?.isActive("bold"), run: () => chain()?.toggleBold().run() },
      { label: "مائل (Ctrl+I)", icon: Italic, active: editor?.isActive("italic"), run: () => chain()?.toggleItalic().run() },
      { label: "تسطير (Ctrl+U)", icon: Underline, active: editor?.isActive("underline"), run: () => chain()?.toggleUnderline().run() },
      { label: "يتوسطه خط", icon: Strikethrough, active: editor?.isActive("strike"), run: () => chain()?.toggleStrike().run() },
      { label: "لون النص", icon: Baseline, active: panel === "color", run: () => setPanel(panel === "color" ? null : "color") },
      { label: "تظليل النص", icon: Highlighter, active: panel === "highlight", run: () => setPanel(panel === "highlight" ? null : "highlight") }] },
    { name: "المحاذاة", tools: [
      { label: "محاذاة لليمين", icon: AlignRight, active: editor?.isActive({ textAlign: "right" }), run: () => align("right") },
      { label: "توسيط", icon: AlignCenter, active: editor?.isActive({ textAlign: "center" }), run: () => align("center") },
      { label: "محاذاة لليسار", icon: AlignLeft, active: editor?.isActive({ textAlign: "left" }), run: () => align("left") },
      { label: "ضبط السطور", icon: AlignJustify, active: editor?.isActive({ textAlign: "justify" }), run: () => align("justify") }] },
    { name: "الفقرة", tools: [
      { label: "قائمة نقطية", icon: List, active: editor?.isActive("bulletList"), run: () => chain()?.toggleBulletList().run() },
      { label: "قائمة مرقمة", icon: ListOrdered, active: editor?.isActive("orderedList"), run: () => chain()?.toggleOrderedList().run() },
      { label: "قائمة مهام", icon: ListChecks, active: editor?.isActive("taskList"), run: () => chain()?.toggleTaskList().run() },
      { label: "اقتباس", icon: Quote, active: editor?.isActive("blockquote"), run: () => chain()?.toggleBlockquote().run() },
      { label: "خط فاصل", icon: Minus, run: () => chain()?.setHorizontalRule().run() }] },
    { name: "إدراج", tools: [
      { label: "رابط (Ctrl+K)", icon: Link2, active: editor?.isActive("link") || panel === "link", run: openLink },
      { label: "إزالة الرابط", icon: Unlink, disabled: !editor?.isActive("link"), run: () => chain()?.extendMarkRange("link").unsetLink().run() },
      { label: "نص برمجي", icon: Code, active: editor?.isActive("code"), run: () => chain()?.toggleCode().run() },
      { label: "مربع نص ثابت", icon: SquareCode, active: editor?.isActive("codeBlock"), run: () => chain()?.toggleCodeBlock().run() }] },
    ...(tables ? [{ name: "الجداول", tools: [
      { label: "إدراج جدول", icon: Table2, run: () => chain()?.insertTable({ rows: 3, cols: 3, withHeaderRow: true }).run() },
      { label: "إضافة صف", icon: BetweenHorizontalEnd, disabled: !editor?.can().addRowAfter(), run: () => chain()?.addRowAfter().run() },
      { label: "إضافة صف قبل الحالي", icon: BetweenHorizontalStart, disabled: !editor?.can().addRowBefore(), run: () => chain()?.addRowBefore().run() },
      { label: "إضافة عمود", icon: BetweenVerticalEnd, disabled: !editor?.can().addColumnAfter(), run: () => chain()?.addColumnAfter().run() },
      { label: "إضافة عمود قبل الحالي", icon: BetweenVerticalStart, disabled: !editor?.can().addColumnBefore(), run: () => chain()?.addColumnBefore().run() },
      { label: "صف العناوين", icon: PanelTop, disabled: !editor?.can().toggleHeaderRow(), run: () => chain()?.toggleHeaderRow().run() },
      { label: "حذف الصف", icon: X, disabled: !editor?.can().deleteRow(), run: () => chain()?.deleteRow().run() },
      { label: "حذف العمود", icon: Minus, disabled: !editor?.can().deleteColumn(), run: () => chain()?.deleteColumn().run() },
      { label: "حذف الجدول", icon: Trash2, disabled: !editor?.can().deleteTable(), run: () => chain()?.deleteTable().run() }] }] : []),
    { name: "أدوات", tools: [
      { label: "مسح التنسيق", icon: Eraser, run: () => chain()?.unsetAllMarks().clearNodes().run() },
      ...(tall ? [{ label: full ? "إنهاء ملء الشاشة (Esc)" : "ملء الشاشة", icon: full ? Minimize2 : Maximize2, active: full, run: () => setFull(!full) }] : [])] },
  ];
  const swatches = panel === "color" ? TEXT_COLORS : HIGHLIGHT_COLORS;
  const paint = (value: string | null) => { if (panel === "color") { if (value) chain()?.setColor(value).run(); else chain()?.unsetColor().run(); } else if (value) chain()?.setBackgroundColor(value).run(); else chain()?.unsetBackgroundColor().run(); };
  const words = editor && mode === "editor" ? editor.getText().trim().split(/\s+/).filter(Boolean).length : null;
  return <section className={styles.field} aria-label={`محرر ${label}`}>
    <header className={styles.heading}><strong id={`${id}-title`}>{label}</strong>{optional && <small>اختياري</small>}</header>
    <div className={`${styles.frame} ${tall ? styles.tall : ""} ${asDocument ? styles.document : ""} ${full ? styles.full : ""}`}>
      <div className={styles.topbar}>
        <div className={styles.tabs} role="tablist" aria-label={`وضع ${label}`}>
          {([['editor', 'محرر', Pencil], ['markdown', 'Markdown', Code2], ['preview', previewLabel, Eye]] as const).map(([key, title, Icon]) => <button type="button" key={key} role="tab" aria-selected={mode === key} aria-controls={`${id}-panel`} id={`${id}-${key}`} onClick={() => setMode(key)}><Icon size={15}/>{title}</button>)}
        </div>
        <button type="button" className={styles.import} disabled={importPending} onClick={() => fileInput.current?.click()}><Upload size={15}/>{importPending ? "جارٍ الاستيراد…" : "استيراد .md"}</button>
        <input ref={fileInput} type="file" accept=".md,text/markdown,text/plain" className={styles.file} aria-label={`استيراد ملف ${label}`} onChange={event => void importFile(event.target.files?.[0])}/>
      </div>
      {mode === "editor" && <div className={styles.toolbar} role="toolbar" aria-label={`تنسيق ${label}`}>
        <span className={styles.section}><span className={styles.group}>
          <select aria-label={`نمط النص في ${label}`} disabled={!editor} value={editor?.isActive("heading", { level: 1 }) ? "1" : editor?.isActive("heading", { level: 2 }) ? "2" : editor?.isActive("heading", { level: 3 }) ? "3" : "0"} onChange={event => event.target.value === "0" ? editor?.chain().focus().setParagraph().run() : editor?.chain().focus().setHeading({ level: Number(event.target.value) as 1 | 2 | 3 }).run()}><option value="0">نص عادي</option><option value="1">عنوان رئيسي</option><option value="2">عنوان فرعي</option><option value="3">عنوان صغير</option></select>
          <select aria-label={`حجم النص في ${label}`} disabled={!editor} value={editor?.getAttributes("textStyle").fontSize ?? ""} onChange={event => event.target.value ? editor?.chain().focus().setFontSize(event.target.value).run() : editor?.chain().focus().unsetFontSize().run()}><option value="">الحجم</option>{[12,14,16,18,20,24,28,32].map(size => <option key={size} value={`${size}px`}>{size}</option>)}</select>
        </span>{asDocument && <small aria-hidden="true">النمط</small>}</span>
        {groups.map(group => <span key={group.name} className={styles.section}>
          <span className={styles.group} role="group" aria-label={`${group.name} في ${label}`}>
            {group.tools.map(tool => <button type="button" key={tool.label} aria-label={tool.label} title={tool.label} aria-pressed={tool.active ?? undefined} disabled={!editor || tool.disabled} onMouseDown={event => event.preventDefault()} onClick={tool.run}><tool.icon size={asDocument ? 18 : 17}/></button>)}
          </span>
          {asDocument && <small aria-hidden="true">{group.name}</small>}
        </span>)}
      </div>}
      {mode === "editor" && (panel === "color" || panel === "highlight") && <div className={styles.panel} role="group" aria-label={panel === "color" ? "ألوان النص" : "ألوان التظليل"}>
        <strong>{panel === "color" ? "لون النص" : "التظليل"}</strong>
        {swatches.map(([value, name]) => <button type="button" key={value} className={styles.swatch} style={{ background: value }} aria-label={name} title={name} onMouseDown={event => event.preventDefault()} onClick={() => paint(value)}/>)}
        <label className={styles.custom}>لون آخر<input type="color" aria-label={panel === "color" ? `لون النص في ${label}` : `لون التظليل في ${label}`} defaultValue="#0074b8" onChange={event => paint(event.target.value)}/></label>
        <button type="button" className={styles.textButton} onMouseDown={event => event.preventDefault()} onClick={() => paint(null)}>{panel === "color" ? "اللون الأصلي" : "بلا تظليل"}</button>
        <button type="button" className={styles.close} aria-label="إغلاق لوحة الألوان" onClick={() => setPanel(null)}><X size={15}/></button>
      </div>}
      {mode === "editor" && panel === "link" && <div className={styles.panel} role="group" aria-label="الرابط">
        <strong>الرابط</strong>
        <input type="url" dir="ltr" className={styles.linkInput} aria-label={`عنوان الرابط في ${label}`} placeholder="https://example.com" value={link} onChange={event => setLink(event.target.value)} onKeyDown={event => { if (event.key === "Enter") { event.preventDefault(); applyLink(); } }}/>
        <button type="button" className={styles.textButton} onClick={applyLink}><Check size={15}/>{link.trim() ? "تطبيق" : "إزالة الرابط"}</button>
        <button type="button" className={styles.close} aria-label="إغلاق لوحة الرابط" onClick={() => setPanel(null)}><X size={15}/></button>
      </div>}
      <div id={`${id}-panel`} role="tabpanel" aria-labelledby={`${id}-${mode}`} className={styles.body}>
        <div hidden={mode !== "editor"}><EditorContent editor={editor}/>{!editor && <p role="status">جارٍ تجهيز المحرر…</p>}</div>
        {mode === "markdown" && <textarea aria-label={`مصدر Markdown — ${label}`} dir="auto" maxLength={limit} value={instructionSource(value)} onChange={event => { setError(""); changed(encodeInstruction(event.target.value)); }} placeholder={placeholder ?? "# عنوان التعليمات"} spellCheck={false}/>}
        {mode === "preview" && (preview ?? (value.trim() ? <InstructionContent value={value}/> : <p className={styles.empty}>اكتب التعليمات لمعاينة طريقة عرضها هنا.</p>))}
      </div>
      <footer><span>{hint}</span>{words !== null && <span>{words} كلمة</span>}<bdi className={instructionSource(value).length > limit ? styles.limit : ""}>{instructionSource(value).length} / {limit}</bdi></footer>
    </div>
    {(error || instructionSource(value).length > limit) && <p role="alert" className={styles.error}>{error || "التعليمات طويلة؛ اختصر النص أو التنسيق قبل الحفظ."}</p>}
    {mode === "markdown" && <small>الألوان والأحجام تحفظ بوسوم تنسيق بسيطة داخل Markdown.</small>}
  </section>;
}
