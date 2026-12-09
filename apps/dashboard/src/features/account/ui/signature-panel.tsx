"use client";
import { useRef, useState } from "react";
import { Button } from "@/shared/ui/button";
import { Card } from "@/shared/ui/card";
import { InlineMessage } from "@/shared/ui/inline-message";
import { SignaturePad, SignaturePreview, type SignatureStrokes } from "@/shared/ui/signature-pad";
import { readSavedSignature, writeSavedSignature, SavedSignatureError } from "@/shared/lib/saved-signature";

/** The user's own saved signature in «حسابي»: view it, draw a new one, or delete it. */
export function SignaturePanel({ initialRevision = 0, initialStrokes = null }: { initialRevision?: number; initialStrokes?: SignatureStrokes | null }) {
  const busy = useRef(false);
  const [revision, setRevision] = useState(initialRevision);
  const [savedStrokes, setSavedStrokes] = useState<SignatureStrokes | null>(initialStrokes);
  const [drawing, setDrawing] = useState(false);
  const [draft, setDraft] = useState<SignatureStrokes>([]);
  const [pending, setPending] = useState(false);
  const [uncertain, setUncertain] = useState(false);
  const [confirmRemove, setConfirmRemove] = useState(false);
  const [feedback, setFeedback] = useState<{ error: boolean; text: string } | null>(null);

  async function save(remove: boolean) {
    if (busy.current || uncertain || (!remove && draft.length === 0)) return;
    busy.current = true; setPending(true); setFeedback(null);
    try {
      const result = await writeSavedSignature(remove ? null : draft, revision);
      setRevision(result.revision); setSavedStrokes(remove ? null : draft); setDraft([]); setDrawing(false); setConfirmRemove(false);
      setFeedback({ error: false, text: remove ? "تم حذف توقيعك المحفوظ." : "تم حفظ توقيعك." });
    } catch (error) {
      if (error instanceof SavedSignatureError && error.uncertain) setUncertain(true);
      setFeedback({ error: true, text: error instanceof Error ? error.message : "تعذر حفظ التوقيع." });
    } finally { busy.current = false; setPending(false); }
  }
  async function reload() {
    if (busy.current) return; busy.current = true; setPending(true);
    try { const result = await readSavedSignature(); setRevision(result.revision); setSavedStrokes(result.strokes); setDraft([]); setDrawing(false); setConfirmRemove(false); setUncertain(false); setFeedback(null); }
    catch (error) { setFeedback({ error: true, text: error instanceof Error ? error.message : "تعذر تحميل توقيعك المحفوظ." }); }
    finally { busy.current = false; setPending(false); }
  }

  return <Card className="p-6 sm:p-8">
    <h2 className="text-q-h3 font-bold">توقيعي المحفوظ</h2>
    <p className="mt-2 text-q-ui text-q-text-2">احفظ توقيعك مرة واحدة، ثم ضعه في مربع توقيع المحضر بزر «استخدام توقيعي المحفوظ». لا يوقّع النظام عنك: المصادقة تبقى بزر «توقيع ومصادقة»، وتغيير التوقيع هنا لا يغيّر محضراً وقّعته من قبل.</p>
    <div className="mt-4 max-w-xl">
      {drawing ? <SignaturePad value={draft} onChange={(value) => { setDraft(value); setFeedback(null); }} disabled={pending || uncertain} />
        : savedStrokes ? <SignaturePreview strokes={savedStrokes} label="توقيعك المحفوظ" />
        : <p className="rounded-q-control border border-dashed border-q-border-strong bg-q-surface-2 p-6 text-center text-q-ui text-q-text-2">لا يوجد توقيع محفوظ.</p>}
    </div>
    <div className="mt-4 flex flex-wrap gap-3">
      {drawing ? <>
        <Button onClick={() => void save(false)} disabled={draft.length === 0 || uncertain} pending={pending} pendingLabel="جارٍ الحفظ…">حفظ التوقيع</Button>
        <Button variant="secondary" disabled={pending || draft.length === 0} onClick={() => setDraft([])}>مسح</Button>
        <Button variant="ghost" disabled={pending} onClick={() => { setDrawing(false); setDraft([]); setFeedback(null); }}>إلغاء</Button>
      </> : <>
        <Button disabled={pending || uncertain} onClick={() => { setDrawing(true); setDraft([]); setFeedback(null); setConfirmRemove(false); }}>{savedStrokes ? "تغيير التوقيع" : "رسم توقيعي"}</Button>
        {savedStrokes && <Button variant="ghost" disabled={pending || uncertain} onClick={() => setConfirmRemove(true)}>حذف التوقيع</Button>}
      </>}
    </div>
    {drawing && draft.length === 0 && !uncertain && <p className="mt-2 text-q-caption text-q-text-3">ارسم توقيعك في المربع لتفعيل الحفظ.</p>}
    {confirmRemove && <div className="mt-4 flex flex-wrap items-center gap-3 rounded-q-control border border-q-border p-4"><p className="text-q-ui">حذف توقيعك المحفوظ؟ المحاضر التي وقّعتها لا تتأثر.</p><Button variant="danger" pending={pending} disabled={uncertain} onClick={() => void save(true)}>تأكيد الحذف</Button><Button variant="ghost" disabled={pending} onClick={() => setConfirmRemove(false)}>إلغاء</Button></div>}
    {feedback && <InlineMessage tone={feedback.error ? "error" : "success"} className="mt-4">{feedback.text}</InlineMessage>}
    {uncertain && <div className="mt-4"><p className="mb-3 text-q-caption text-q-text-2">التعديل متوقف حتى التحقق من التوقيع المحفوظ.</p><Button variant="secondary" pending={pending} onClick={() => void reload()}>إعادة تحميل التوقيع</Button></div>}
  </Card>;
}
