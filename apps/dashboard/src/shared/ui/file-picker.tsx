"use client";

import { useId } from "react";
import { Paperclip } from "lucide-react";
import { cn } from "@/shared/lib/utils";

type Props = {
  /** The field's name; also the accessible name of the file input. */
  label: string;
  accept?: string;
  multiple?: boolean;
  disabled?: boolean;
  /** What is chosen now, so the field never shows the browser's own (English) wording. */
  chosen?: readonly File[];
  onChange: (files: File[]) => void;
  /** Allowed types and sizes, under the field. */
  hint?: string;
  className?: string;
};

/**
 * A file field in the product's language and look. The browser's native file
 * input writes «Choose File / No file chosen» in the browser's language and its
 * own font; it stays in the page for the keyboard, screen readers and tests,
 * and this button and line stand in for its visible part.
 */
export function FilePicker({ label, accept, multiple = false, disabled = false, chosen = [], onChange, hint, className }: Props) {
  const id = useId();
  const names = chosen.map((file) => file.name);
  return (
    <div className={cn("grid gap-2", className)}>
      <span className="text-q-ui font-bold text-q-text">{label}</span>
      <div className="flex min-w-0 flex-wrap items-center gap-3">
        <input id={id} type="file" aria-label={label} accept={accept} multiple={multiple} disabled={disabled}
          onChange={(event) => onChange(Array.from(event.target.files ?? []))} className="peer sr-only" />
        <label htmlFor={id} className={cn(
          "inline-flex min-h-11 max-w-full cursor-pointer items-center gap-2 rounded-q-control border border-q-primary bg-q-surface px-4 font-sans text-q-ui font-bold text-q-link hover:bg-q-surface-2",
          "peer-focus-visible:outline peer-focus-visible:outline-3 peer-focus-visible:outline-q-focus",
          disabled && "cursor-not-allowed border-q-border bg-q-neutral-soft text-q-text-3 hover:bg-q-neutral-soft",
        )}>
          <Paperclip size={16} aria-hidden="true" />
          {multiple ? "اختيار ملفات" : "اختيار ملف"}
        </label>
        <span aria-live="polite" className="min-w-0 break-all text-q-caption text-q-text-2">
          {names.length === 0 ? (multiple ? "لم تُختر ملفات" : "لم يُختر ملف") : names.length === 1 ? names[0] : `${names.length} ملفات: ${names.join("، ")}`}
        </span>
      </div>
      {hint && <span className="text-q-caption font-normal text-q-text-2">{hint}</span>}
    </div>
  );
}
