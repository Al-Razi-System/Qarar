"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { Button } from "@/shared/ui/button";
import { Dialog } from "@/shared/ui/dialog";
import { FilePicker } from "@/shared/ui/file-picker";
import { InlineMessage } from "@/shared/ui/inline-message";
import { SelfAvatar } from "@/shared/ui/self-avatar";

type TargetUser = { id: string; full_name_ar: string };
type Metadata = { user_id: string; revision: number; has_image: boolean };
type Feedback = { tone: "error" | "success"; text: string };

export function ManagedUserAvatarDialog({ user, onClose }: { user: TargetUser; onClose: () => void }) {
  return (
    <Dialog title="إدارة الصورة الشخصية" description={user.full_name_ar} onClose={onClose} size="lg">
      <ManagedUserAvatarEditor user={user} />
    </Dialog>
  );
}

export function ManagedUserAvatarEditor({ user }: { user: TargetUser }) {
  const busy = useRef(false);
  const [metadata, setMetadata] = useState<Metadata | null>(null);
  const [file, setFile] = useState<File | null>(null);
  const [pending, setPending] = useState(false);
  const [uncertain, setUncertain] = useState(false);
  const [confirmRemove, setConfirmRemove] = useState(false);
  const [feedback, setFeedback] = useState<Feedback | null>(null);

  const reload = useCallback(async () => {
    if (busy.current) return;
    busy.current = true;
    setPending(true);
    try {
      const response = await fetch(`/api/admin/users/${user.id}/avatar?metadata=1`, { cache: "no-store" });
      const result = await response.json().catch(() => null);
      if (!response.ok || result?.user_id !== user.id || !Number.isInteger(result?.revision)) {
        throw new Error(result?.message ?? "تعذر تحميل صورة المستخدم.");
      }
      setMetadata(result);
      setFile(null);
      setConfirmRemove(false);
      setUncertain(false);
      setFeedback(null);
    } catch (error) {
      setFeedback({ tone: "error", text: error instanceof Error ? error.message : "تعذر تحميل صورة المستخدم." });
    } finally {
      busy.current = false;
      setPending(false);
    }
  }, [user.id]);

  useEffect(() => {
    const timer = window.setTimeout(() => { void reload(); }, 0);
    return () => window.clearTimeout(timer);
  }, [reload]);

  async function save(remove: boolean) {
    if (busy.current || uncertain || !metadata) return;
    if (!remove && (!file || file.size > 2 * 1024 * 1024 || !["image/png", "image/jpeg"].includes(file.type))) {
      setFeedback({ tone: "error", text: "اختر صورة PNG أو JPEG لا تتجاوز 2 ميجابايت." });
      return;
    }
    busy.current = true;
    setPending(true);
    setFeedback(null);
    const body = new FormData();
    body.set("revision", String(metadata.revision));
    body.set("request_id", crypto.randomUUID());
    if (file && !remove) body.set("file", file);
    try {
      const response = await fetch(`/api/admin/users/${user.id}/avatar`, { method: remove ? "DELETE" : "POST", body });
      const result = await response.json().catch(() => null);
      if (response.status === 409 || response.status >= 500 || (response.ok && result?.saved !== true)) setUncertain(true);
      if (!response.ok || result?.saved !== true || result?.user_id !== user.id || !Number.isInteger(result?.revision)) {
        throw new Error(result?.message ?? "تعذر تأكيد حفظ الصورة؛ أعد تحميلها قبل المحاولة.");
      }
      setMetadata({ user_id: user.id, revision: result.revision, has_image: result.has_image });
      setFile(null);
      setConfirmRemove(false);
      setFeedback({ tone: "success", text: remove ? "تمت إزالة صورة المستخدم." : "تم حفظ صورة المستخدم." });
    } catch (error) {
      if (error instanceof TypeError) setUncertain(true);
      setFeedback({
        tone: "error",
        text: error instanceof Error && !(error instanceof TypeError)
          ? error.message
          : "انقطع الاتصال. أعد تحميل الصورة للتحقق من النتيجة.",
      });
    } finally {
      busy.current = false;
      setPending(false);
    }
  }

  return (
    <section aria-label="الصورة الشخصية" className="rounded-q-card border border-q-border bg-q-bg p-4 sm:p-5">
      <h3 className="m-0 text-q-body font-bold text-q-text">الصورة الشخصية</h3>
      <div className="flex flex-col gap-5 sm:flex-row sm:items-center">
        <SelfAvatar
          name={user.full_name_ar}
          large
          source={`/api/admin/users/${user.id}/avatar?revision=${metadata?.revision ?? 0}`}
        />
        <div className="min-w-0 flex-1">
          <p className="m-0 text-q-ui text-q-text-2">PNG أو JPEG، حتى 2 ميجابايت.</p>
          <FilePicker
            key={metadata?.revision ?? "loading"}
            className="mt-4"
            label="اختيار صورة المستخدم"
            accept="image/png,image/jpeg"
            disabled={pending || uncertain || !metadata}
            chosen={file ? [file] : []}
            onChange={(files) => { setFile(files[0] ?? null); setFeedback(null); }}
          />
          <div className="mt-4 flex flex-wrap gap-3">
            <Button disabled={!file || uncertain || !metadata} pending={pending} pendingLabel="جارٍ الحفظ…" onClick={() => void save(false)}>
              حفظ الصورة
            </Button>
            {metadata?.has_image && (
              <Button variant="ghost" disabled={pending || uncertain} onClick={() => setConfirmRemove(true)}>
                إزالة الصورة
              </Button>
            )}
          </div>
        </div>
      </div>
      {confirmRemove && (
        <div className="flex flex-wrap items-center gap-3 rounded-q-control border border-q-border p-4">
          <p className="m-0 flex-1 text-q-ui">إزالة صورة {user.full_name_ar} والعودة إلى الأحرف الأولى؟</p>
          <Button variant="danger" disabled={uncertain} pending={pending} onClick={() => void save(true)}>تأكيد الإزالة</Button>
          <Button variant="ghost" disabled={pending} onClick={() => setConfirmRemove(false)}>إلغاء</Button>
        </div>
      )}
      {feedback && <InlineMessage tone={feedback.tone}>{feedback.text}</InlineMessage>}
      {uncertain && (
        <div className="flex flex-wrap items-center gap-3">
          <p className="m-0 flex-1 text-q-caption text-q-text-2">أُوقف التعديل حتى التحقق من النسخة المحفوظة.</p>
          <Button variant="secondary" pending={pending} onClick={() => void reload()}>إعادة تحميل الصورة</Button>
        </div>
      )}
    </section>
  );
}
