import { useState } from "react";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";
import { InstructionEditor } from "./instruction-editor";
import { encodeInstruction, instructionHtml } from "../content/instruction-markdown";
import { serializeInstruction } from "../content/instruction-serialization";

function Harness({ initial = "" }) {
  const [value, setValue] = useState(initial);
  return <><InstructionEditor label="تعليمات التقديم" value={value} onChange={setValue} hint="تظهر لمقدم الموضوع"/><output data-testid="stored">{value}</output></>;
}
// jsdom has no layout; the editor asks for caret rectangles when it scrolls the selection into view.
Range.prototype.getClientRects = () => [] as unknown as DOMRectList;
Range.prototype.getBoundingClientRect = () => new DOMRect();
Element.prototype.getClientRects = () => [] as unknown as DOMRectList;

describe("InstructionEditor", () => {
  it("preserves old literal text without writing on mount and previews Markdown safely", async () => {
    const user = userEvent.setup(); render(<Harness initial="نص **قديم**"/>);
    expect(await screen.findByRole("textbox", { name: "تعليمات التقديم" })).toHaveTextContent("نص **قديم**");
    expect(screen.getByTestId("stored")).toHaveTextContent("نص **قديم**");
    await user.click(screen.getByRole("tab", { name: "Markdown" }));
    const source = screen.getByLabelText("مصدر Markdown — تعليمات التقديم");
    await user.clear(source); await user.type(source, "# التقديم\n\n**أرفق الخطة**");
    await user.click(screen.getByRole("tab", { name: "عرض" }));
    expect(screen.getByRole("heading", { name: "التقديم" })).toBeInTheDocument();
    expect(screen.getByRole("tabpanel").querySelector(':scope > div[dir="auto"] strong')).toHaveTextContent("أرفق الخطة");
    await user.click(screen.getByRole("tab", { name: "محرر" }));
    expect(screen.getByRole("textbox", { name: "تعليمات التقديم" }).querySelector("h1")).toHaveTextContent("التقديم");
    expect(screen.getByTestId("stored").textContent).toBe(encodeInstruction("# التقديم\n\n**أرفق الخطة**"));
  });
  it("imports md locally and preserves the previous content on a read failure", async () => {
    const user = userEvent.setup(); render(<Harness initial="النص السابق"/>);
    await screen.findByRole("textbox", { name: "تعليمات التقديم" });
    const file = new File(["# ملف التعليمات"], "guide.md", { type: "text/markdown" });
    Object.defineProperty(file, "text", { value: async () => "# ملف التعليمات" });
    await user.upload(screen.getByLabelText("استيراد ملف تعليمات التقديم"), file);
    await waitFor(() => expect(screen.getByLabelText("مصدر Markdown — تعليمات التقديم")).toHaveValue("# ملف التعليمات"));
    const broken = new File(["bad"], "broken.md", { type: "text/markdown" });
    Object.defineProperty(broken, "text", { value: async () => { throw new Error("تعذر قراءة الملف"); } });
    await user.upload(screen.getByLabelText("استيراد ملف تعليمات التقديم"), broken);
    expect(await screen.findByRole("alert")).toHaveTextContent("تعذر قراءة الملف");
    expect(screen.getByTestId("stored").textContent).toBe(encodeInstruction("# ملف التعليمات"));
  });
  it("round trips headings, bold, underline, sizes and colors without unsafe CSS", () => {
    const value = serializeInstruction('<h2>التقديم</h2><p><span style="color: rgb(255, 0, 0); font-size:24px"><strong>الخطة</strong></span> <u>مطلوبة</u></p>');
    const html = instructionHtml(value);
    expect(html).toContain("<h2>التقديم</h2>");
    expect(html).toContain("<strong>الخطة</strong>");
    expect(html).toContain("font-size: 24px");
    expect(html).toContain("color: #ff0000");
    expect(html).toContain("<u>مطلوبة</u>");
    expect(instructionHtml(encodeInstruction('<span style="position:fixed;color:#ff0000;background:url(https://x)">آمن</span>'))).not.toMatch(/position|background|https/);
  });
  it("round trips alignment, highlight, strike and links, and keeps alignment and marks in their own places", () => {
    const value = serializeInstruction('<h1 style="text-align: center">محضر <strong>الاجتماع</strong></h1><p style="text-align: justify">فقرة <span style="background-color: rgb(254, 240, 138)">مظللة</span> و<s>ملغاة</s> و<a href="https://example.com/a">رابط</a></p><p>عادية</p>');
    const html = instructionHtml(value);
    expect(html).toContain('<h1 style="text-align: center">محضر <strong>الاجتماع</strong></h1>');
    expect(html).toMatch(/<p style="text-align: justify">/);
    expect(html).toContain("background-color: #fef08a");
    expect(html).toMatch(/<(s|del)>ملغاة<\/(s|del)>/);
    expect(html).toContain('href="https://example.com/a"');
    expect(html).toContain("<p>عادية</p>");
    const hostile = instructionHtml(encodeInstruction('<p style="text-align:center;position:fixed;color:#ff0000">نص</p><span style="text-align:center;background-color:#fef08a;background-image:url(x)">ظل</span>'));
    expect(hostile).toContain('<p style="text-align: center">');
    expect(hostile).not.toMatch(/position|url\(|color: #ff0000/);
    expect(hostile).toContain('<span style="background-color: #fef08a">');
  });
  it("keeps the words of a decision findable in formatted minutes", async () => {
    const { plainMinutesText } = await import("@/features/meetings/model/minutes-decisions");
    const value = serializeInstruction('<p style="text-align: center">قرر المجلس <span style="background-color: rgb(254, 240, 138)">الموافقة</span> على الخطة</p>');
    expect(plainMinutesText(value)).toBe("قرر المجلس الموافقة على الخطة");
  });
  it("offers the formatting tools and applies them to the text", async () => {
    const user = userEvent.setup(); render(<Harness initial={encodeInstruction("فقرة المحضر")}/>);
    const box = await screen.findByRole("textbox", { name: "تعليمات التقديم" });
    for (const name of ["عريض (Ctrl+B)", "يتوسطه خط", "توسيط", "ضبط السطور", "قائمة مهام", "خط فاصل", "رابط (Ctrl+K)", "لون النص", "تظليل النص", "مسح التنسيق"]) expect(screen.getByRole("button", { name })).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "توسيط" }));
    await waitFor(() => expect(box.querySelector("p")?.getAttribute("style")).toContain("text-align: center"));
    expect(screen.getByTestId("stored").textContent).toContain('<p style="text-align: center">فقرة المحضر</p>');
    await user.click(screen.getByRole("button", { name: "تظليل النص" }));
    expect(screen.getByRole("group", { name: "ألوان التظليل" })).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "رابط (Ctrl+K)" }));
    await user.type(screen.getByLabelText("عنوان الرابط في تعليمات التقديم"), "غير صالح");
    await user.click(screen.getByRole("button", { name: "تطبيق" }));
    expect(screen.getByRole("alert")).toHaveTextContent("اكتب رابطاً صحيحاً");
  });
  it("updates when another classification is opened and reports overlong content without truncation", async () => {
    const onChange = vi.fn();
    const view = render(<InstructionEditor label="تعليمات التقديم" value="قديم" onChange={onChange} hint="اختياري"/>);
    await screen.findByRole("textbox", { name: "تعليمات التقديم" });
    view.rerender(<InstructionEditor label="تعليمات التقديم" value={encodeInstruction("## جديد")} onChange={onChange} hint="اختياري"/>);
    await waitFor(() => expect(screen.getByRole("textbox", { name: "تعليمات التقديم" }).querySelector("h2")).toHaveTextContent("جديد"));
    view.rerender(<InstructionEditor label="تعليمات التقديم" value={"ن".repeat(10001)} onChange={onChange} hint="اختياري"/>);
    expect(screen.getByRole("alert")).toHaveTextContent("التعليمات طويلة");
    expect(onChange).not.toHaveBeenCalled();
  });
  it("rejects oversized imports and preserves existing text", async () => {
    const user = userEvent.setup(); render(<Harness initial="محفوظ"/>);
    const file = new File(["x".repeat(40001)], "large.md", { type: "text/markdown" });
    await user.upload(screen.getByLabelText("استيراد ملف تعليمات التقديم"), file);
    expect(await screen.findByRole("alert")).toHaveTextContent("40 كيلوبايت");
    expect(screen.getByTestId("stored")).toHaveTextContent("محفوظ");
  });
});
