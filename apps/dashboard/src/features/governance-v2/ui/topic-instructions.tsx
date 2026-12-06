"use client";

import { useId, useState } from "react";
import { BookOpen, ChevronDown } from "lucide-react";
import styles from "./topic-instructions.module.css";
import { InstructionContent } from "@/shared/content/instruction-content";

export function TopicInstructions({ title, text }: { title: string; text?: string | null }) {
  const [open, setOpen] = useState(true);
  const bodyId = useId();
  if (!text?.trim()) return null;
  return <section className={styles.panel} aria-label={title}>
    <button type="button" className={styles.heading} aria-expanded={open} aria-controls={bodyId} onClick={() => setOpen(value => !value)}>
      <BookOpen size={18} aria-hidden="true"/><h3>{title}</h3><span>{open ? "إخفاء" : "عرض"}</span>
      <ChevronDown size={16} aria-hidden="true" className={open ? styles.chevronOpen : styles.chevron}/>
    </button>
    {open && <div id={bodyId} className={styles.body}><InstructionContent value={text}/></div>}
  </section>;
}
