import type { SignatureStrokes } from "@/shared/ui/signature-pad";

/** The signed-in user's own saved signature, as `/api/account/signature` returns it. */
export type SavedSignature = { revision: number; has_signature: boolean; strokes: SignatureStrokes | null };

/** A failed read or write. `uncertain` means the result is unknown and must be read again before another write. */
export class SavedSignatureError extends Error {
  constructor(message: string, readonly uncertain: boolean) { super(message); }
}

export async function readSavedSignature(): Promise<SavedSignature> {
  let response: Response;
  try { response = await fetch("/api/account/signature", { cache: "no-store" }); }
  catch { throw new SavedSignatureError("انقطع الاتصال أثناء تحميل توقيعك المحفوظ.", false); }
  const result = await response.json().catch(() => null);
  if (!response.ok || !Number.isInteger(result?.revision)) throw new SavedSignatureError(result?.message ?? "تعذر تحميل توقيعك المحفوظ.", false);
  return { revision: result.revision, has_signature: result.has_signature === true, strokes: result.has_signature === true ? result.strokes : null };
}

/** Saves `strokes` as the user's signature, or removes it when `strokes` is null. */
export async function writeSavedSignature(strokes: SignatureStrokes | null, revision: number): Promise<{ revision: number; has_signature: boolean }> {
  let response: Response;
  try {
    response = await fetch("/api/account/signature", {
      method: strokes ? "PUT" : "DELETE", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ revision, request_id: crypto.randomUUID(), ...(strokes ? { strokes } : {}) }),
    });
  } catch { throw new SavedSignatureError("انقطع الاتصال. أعد تحميل توقيعك المحفوظ للتحقق من النتيجة.", true); }
  const result = await response.json().catch(() => null);
  if (!response.ok || result?.saved !== true || !Number.isInteger(result.revision)) {
    throw new SavedSignatureError(result?.message ?? "تعذر تأكيد حفظ التوقيع؛ أعد تحميله قبل المحاولة.", response.status >= 500 || response.status === 409 || response.ok);
  }
  return { revision: result.revision, has_signature: result.has_signature === true };
}
