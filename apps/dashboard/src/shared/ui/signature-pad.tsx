"use client";
import { useEffect, useRef, useState } from "react";
import { cn } from "@/shared/lib/utils";

/** A drawn signature: strokes of points, each coordinate a fraction of the pad's width and height. */
export type SignatureStrokes = Array<Array<[number, number]>>;

/** True when two drawings are the same strokes, point for point. */
export function sameSignature(a: SignatureStrokes | null | undefined, b: SignatureStrokes | null | undefined) {
  return JSON.stringify(a ?? []) === JSON.stringify(b ?? []);
}

/** The box a person draws their signature in, with mouse, pen or touch. */
export function SignaturePad({ value, onChange, disabled = false }: { value: SignatureStrokes; onChange: (value: SignatureStrokes) => void; disabled?: boolean }) {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const drawing = useRef(false);
  const current = useRef<Array<[number, number]>>([]);
  const [preview, setPreview] = useState<Array<[number, number]>>([]);
  useEffect(() => {
    const canvas = canvasRef.current; if (!canvas) return;
    const rect = canvas.getBoundingClientRect(); const ratio = window.devicePixelRatio || 1;
    canvas.width = Math.max(1, Math.round(rect.width * ratio)); canvas.height = Math.max(1, Math.round(rect.height * ratio));
    const context = canvas.getContext("2d"); if (!context) return;
    context.setTransform(ratio, 0, 0, ratio, 0, 0); context.clearRect(0, 0, rect.width, rect.height);
    context.strokeStyle = getComputedStyle(canvas).getPropertyValue("--q-text").trim(); context.lineWidth = 2.4; context.lineCap = "round"; context.lineJoin = "round";
    [...value, preview].filter((stroke) => stroke.length > 0).forEach((stroke) => { context.beginPath(); stroke.forEach(([x, y], index) => { const px = x * rect.width, py = y * rect.height; if (index === 0) context.moveTo(px, py); else context.lineTo(px, py); }); context.stroke(); });
  }, [preview, value]);
  function point(event: React.PointerEvent<HTMLCanvasElement>): [number, number] { const rect = event.currentTarget.getBoundingClientRect(); return [(event.clientX - rect.left) / rect.width, (event.clientY - rect.top) / rect.height]; }
  function finishStroke() {
    if (!drawing.current) return;
    drawing.current = false;
    if (current.current.length > 1) onChange([...value, current.current]);
    current.current = [];
    setPreview([]);
  }
  return <div>
    <canvas ref={canvasRef}
      onPointerDown={(event) => { if (disabled) return; event.currentTarget.setPointerCapture(event.pointerId); drawing.current = true; current.current = [point(event)]; setPreview(current.current); }}
      onPointerMove={(event) => { if (!drawing.current) return; current.current = [...current.current, point(event)]; setPreview(current.current); }}
      onPointerUp={finishStroke} onPointerCancel={finishStroke}
      className={cn("h-52 w-full touch-none rounded-q-control border-2 border-dashed border-q-primary bg-q-surface-2", disabled && "opacity-60")}
      aria-label="مربع رسم التوقيع" aria-disabled={disabled || undefined} />
    <p className="mt-2 text-center text-q-caption text-q-text-2">ارسم توقيعك بالفأرة أو القلم أو اللمس داخل المربع.</p>
  </div>;
}

/** A drawn signature shown as it was drawn, not editable. */
export function SignaturePreview({ strokes, label, className }: { strokes: SignatureStrokes; label: string; className?: string }) {
  return <svg role="img" aria-label={label} viewBox="0 0 1 1" preserveAspectRatio="none" className={cn("h-52 w-full rounded-q-control border border-q-border bg-q-surface-2 text-q-text", className)}>
    {strokes.filter((stroke) => stroke.length > 1).map((stroke, index) => <polyline key={index} points={stroke.map(([x, y]) => `${x},${y}`).join(" ")} fill="none" stroke="currentColor" strokeWidth={2.4} strokeLinecap="round" strokeLinejoin="round" vectorEffect="non-scaling-stroke" />)}
  </svg>;
}
