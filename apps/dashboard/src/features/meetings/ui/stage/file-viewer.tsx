"use client";

import { useState } from "react";
import { Download, FileText, Maximize2, Minus, Plus, ScanLine } from "lucide-react";
import { Dialog } from "@/shared/ui/dialog";
import { cn } from "@/shared/lib/utils";

export type FileViewerProps = {
  fileName: string;
  mimeType: string;
  /** The file as the browser can show it (inline). */
  src: string;
  /** The same file as a download. */
  downloadUrl: string;
  sizeLabel?: string;
  /** Line under the name: who uploaded it and when. */
  detail?: string;
};

const MIN_ZOOM = 25;
const MAX_ZOOM = 400;
const STEP = 25;
const clamp = (value: number) => Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, value));
const arabic = (value: number) => value.toLocaleString("ar-SA-u-nu-latn");
const toolButton = "grid h-11 w-11 shrink-0 place-items-center rounded-q-control border border-q-border bg-q-surface text-q-text hover:bg-q-surface-2 disabled:cursor-not-allowed disabled:border-q-border disabled:bg-q-neutral-soft disabled:text-q-text-3";

/** A PDF in the browser's own viewer (pages, zoom, search), at the width of the sheet. */
function PdfFrame({ fileName, src, tall }: { fileName: string; src: string; tall: boolean }) {
  return <iframe title={`معاينة ${fileName}`} src={`${src}#toolbar=1&navpanes=0&view=FitH`}
    className={cn("w-full rounded-q-control border border-q-border bg-q-surface-2", tall ? "h-full min-h-0 flex-1" : "h-[min(75dvh,48rem)]")} />;
}

/** An image with real zoom: the buttons, Ctrl and the wheel, or the + and - keys; a large one scrolls inside its frame. */
function ImageZoom({ fileName, src, tall }: { fileName: string; src: string; tall: boolean }) {
  const [zoom, setZoom] = useState(100);
  const change = (delta: number) => setZoom((current) => clamp(current + delta));
  return <div className={cn("grid min-h-0 gap-2", tall && "h-full grid-rows-[auto_minmax(0,1fr)]")}>
    <div role="toolbar" aria-label="التحكم في حجم الصورة" className="flex flex-wrap items-center gap-2">
      <button type="button" className={toolButton} aria-label="تصغير" disabled={zoom <= MIN_ZOOM} onClick={() => change(-STEP)}><Minus size={18} aria-hidden="true" /></button>
      <span data-testid="zoom-level" className="min-w-14 text-center text-q-ui font-bold tabular-nums text-q-text">{arabic(zoom)}٪</span>
      <button type="button" className={toolButton} aria-label="تكبير" disabled={zoom >= MAX_ZOOM} onClick={() => change(STEP)}><Plus size={18} aria-hidden="true" /></button>
      <button type="button" className={toolButton} aria-label="حجم الصورة الأصلي" title="حجم الصورة الأصلي" onClick={() => setZoom(100)}><ScanLine size={18} aria-hidden="true" /></button>
    </div>
    <div role="group" aria-label={`معاينة ${fileName}`} tabIndex={0}
      onWheel={(event) => { if (event.ctrlKey) change(event.deltaY < 0 ? STEP : -STEP); }}
      onKeyDown={(event) => { if (event.key === "+" || event.key === "=") change(STEP); if (event.key === "-") change(-STEP); if (event.key === "0") setZoom(100); }}
      className={cn("overflow-auto rounded-q-control border border-q-border bg-q-surface-2 p-2 focus-visible:outline focus-visible:outline-3 focus-visible:outline-q-focus", tall ? "min-h-0" : "max-h-[75dvh]")}>
      {/* eslint-disable-next-line @next/next/no-img-element -- a private, authenticated file: next/image cannot fetch it */}
      <img src={src} alt={fileName} style={{ width: `${zoom}%`, maxWidth: "none" }} className="mx-auto block h-auto" />
    </div>
  </div>;
}

/**
 * A file shown inside the room: a PDF page by page with the browser's zoom and search, an image with its own zoom,
 * full screen for either, and download. A Word file cannot be previewed, so it says so and offers the download.
 */
export function FileViewer({ fileName, mimeType, src, downloadUrl, sizeLabel, detail }: FileViewerProps) {
  const [fullScreen, setFullScreen] = useState(false);
  const pdf = mimeType === "application/pdf";
  const image = mimeType.startsWith("image/");
  const previewable = pdf || image;
  const body = (tall: boolean) => pdf ? <PdfFrame fileName={fileName} src={src} tall={tall} /> : <ImageZoom fileName={fileName} src={src} tall={tall} />;
  return <article className="grid gap-3 rounded-q-card border border-q-border bg-q-surface p-3 sm:p-4">
    <header className="flex flex-wrap items-center gap-3">
      <span className="grid h-11 w-11 shrink-0 place-items-center rounded-q-control bg-q-surface-2 text-q-link"><FileText size={22} aria-hidden="true" /></span>
      <div className="min-w-0 grow basis-56">
        <p className="m-0 break-all text-q-ui font-bold text-q-text">{fileName}</p>
        <p className="m-0 text-q-caption text-q-text-2">{[sizeLabel, detail].filter(Boolean).join(" · ")}</p>
      </div>
      <div className="flex flex-wrap items-center gap-2">
        {previewable && <button type="button" onClick={() => setFullScreen(true)} className="inline-flex min-h-11 items-center gap-2 rounded-q-control border border-q-border bg-q-surface px-4 text-q-ui font-bold text-q-text hover:bg-q-surface-2"><Maximize2 size={16} aria-hidden="true" />ملء الشاشة</button>}
        <a href={downloadUrl} className="inline-flex min-h-11 items-center gap-2 rounded-q-control border border-q-primary bg-q-surface px-4 text-q-ui font-bold text-q-link hover:bg-q-surface-2"><Download size={16} aria-hidden="true" />تنزيل الملف</a>
      </div>
    </header>
    {previewable ? body(false) : <p className="m-0 rounded-q-control bg-q-surface-2 p-4 text-q-ui text-q-text-2">لا تُعاين ملفات Word داخل الغرفة؛ نزّل الملف لقراءته. يُفضَّل رفع المحضر بصيغة PDF ليُعرض على الأعضاء مباشرة.</p>}
    {fullScreen && <Dialog size="full" title={fileName} onClose={() => setFullScreen(false)}><div className="flex h-full min-h-0 flex-col p-3">{body(true)}</div></Dialog>}
  </article>;
}
