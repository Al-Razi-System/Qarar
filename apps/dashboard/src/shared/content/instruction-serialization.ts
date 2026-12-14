import TurndownService from "turndown";
import { gfm } from "turndown-plugin-gfm";
import { encodeInstruction, instructionStyleText, safeInstructionStyle } from "./instruction-markdown";

function hex(color: string) {
  const rgb = color.match(/^rgb\((\d+),\s*(\d+),\s*(\d+)\)$/);
  return rgb ? "#" + rgb.slice(1).map(part => Number(part).toString(16).padStart(2, "0")).join("") : color;
}

/** Browser-only conversion from the editor schema, not a general HTML ingestion API. */
export function serializeInstruction(html: string) {
  const converter = new TurndownService({ headingStyle: "atx", codeBlockStyle: "fenced", bulletListMarker: "-", hr: "---" });
  converter.use(gfm);
  converter.addRule("instructionTextStyle", {
    filter: "span",
    replacement(content, node) {
      const element = node as HTMLElement;
      const style = safeInstructionStyle(`color: ${hex(element.style.color)}; background-color: ${hex(element.style.backgroundColor)}; font-size: ${element.style.fontSize}`);
      const attributes = instructionStyleText(style);
      return attributes && content ? `<span style="${attributes}">${content}</span>` : content;
    },
  });
  converter.addRule("instructionUnderline", { filter: "u", replacement: content => content ? `<u>${content}</u>` : "" });
  // Markdown has no alignment. An aligned top-level paragraph or heading is kept as one HTML block,
  // so its inline marks travel as tags; inside lists, quotes and tables alignment is not stored.
  converter.addRule("instructionAlignedBlock", {
    filter: node => /^(P|H1|H2|H3)$/.test(node.nodeName) && node.parentNode?.nodeName !== "LI" && !node.parentElement?.closest("li,blockquote,table")
      && Boolean(safeInstructionStyle(`text-align: ${(node as HTMLElement).style.textAlign}`).textAlign) && Boolean(node.textContent?.trim()),
    replacement(_content, node) {
      const element = (node as HTMLElement).cloneNode(true) as HTMLElement; const tag = element.nodeName.toLowerCase();
      // Inline colours are rewritten in the one stored form; the reader drops any other spelling.
      element.querySelectorAll("span").forEach(span => {
        const text = instructionStyleText(safeInstructionStyle(`color: ${hex(span.style.color)}; background-color: ${hex(span.style.backgroundColor)}; font-size: ${span.style.fontSize}`));
        if (text) span.setAttribute("style", text); else span.removeAttribute("style");
      });
      const inner = element.innerHTML.replace(/&nbsp;/g, " ").replace(/&amp;(?=\s|$)/g, "&").replace(/\s*\n\s*/g, " ");
      return `\n\n<${tag} style="text-align: ${element.style.textAlign}">${inner}</${tag}>\n\n`;
    },
  });
  return encodeInstruction(converter.turndown(html));
}
