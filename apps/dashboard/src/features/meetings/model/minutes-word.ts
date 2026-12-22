import { instructionHtml } from "@/shared/content/instruction-markdown";

const escape = (value: string) => value.replaceAll("&", "&amp;").replaceAll("<", "&lt;").replaceAll(">", "&gt;").replaceAll('"', "&quot;");

/**
 * The minutes as a document Microsoft Word opens and edits with all its tools: right-to-left Arabic, headings, lists,
 * tables, colours and alignment as written in the editor. The text goes through the same sanitiser as the screen.
 */
export function minutesWordDocument({ title, council, meetingNo, date, content, draft }: {
  title: string; council?: string | null; meetingNo?: string | null; date?: string | null; content: string; draft: boolean;
}) {
  const facts = [council, meetingNo ? `رقم الاجتماع: ${meetingNo}` : null, date ? `التاريخ: ${date}` : null].filter(Boolean).map((fact) => escape(String(fact)));
  return `<!DOCTYPE html>
<html dir="rtl" lang="ar" xmlns:o="urn:schemas-microsoft-com:office:office" xmlns:w="urn:schemas-microsoft-com:office:word" xmlns="http://www.w3.org/TR/REC-html40">
<head>
<meta charset="utf-8">
<title>${escape(title)}</title>
<!--[if gte mso 9]><xml><w:WordDocument><w:View>Print</w:View><w:Zoom>100</w:Zoom><w:DoNotOptimizeForBrowser/></w:WordDocument></xml><![endif]-->
<style>
@page WordSection1 { size: 21cm 29.7cm; margin: 2.5cm 2cm 2.5cm 2cm; }
div.WordSection1 { page: WordSection1; }
body { direction: rtl; font-family: "Sakkal Majalla", "Traditional Arabic", "Arial", sans-serif; font-size: 14pt; line-height: 1.6; }
p, li, td, th, h1, h2, h3 { direction: rtl; text-align: right; }
h1 { font-size: 20pt; text-align: center; } h2 { font-size: 17pt; } h3 { font-size: 15pt; }
table { border-collapse: collapse; width: 100%; } td, th { border: 1px solid #555555; padding: 4pt 6pt; vertical-align: top; }
th { background: #e8eef5; font-weight: bold; }
.facts { text-align: center; color: #333333; } .draft { text-align: center; color: #7a4e00; font-weight: bold; }
</style>
</head>
<body><div class="WordSection1">
<h1>${escape(title)}</h1>
${facts.length ? `<p class="facts">${facts.join(" · ")}</p>` : ""}
${draft ? `<p class="draft">مسودة غير معتمدة</p>` : ""}
${instructionHtml(content)}
</div></body>
</html>`;
}
