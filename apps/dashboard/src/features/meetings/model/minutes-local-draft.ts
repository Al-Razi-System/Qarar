/**
 * A copy of the minutes being written, kept on this device until the server confirms it holds
 * the same text. It survives a reload, a dropped connection and an expired session.
 */
export type LocalMinutesDraft = { text: string; savedAt: string };

const keyOf = (meetingId: string) => `qarar:minutes-draft:${meetingId}`;

export function readLocalMinutesDraft(meetingId: string): LocalMinutesDraft | null {
  try {
    const raw = window.localStorage.getItem(keyOf(meetingId));
    if (!raw) return null;
    const parsed = JSON.parse(raw) as Partial<LocalMinutesDraft> | null;
    return parsed && typeof parsed.text === "string" && typeof parsed.savedAt === "string" ? { text: parsed.text, savedAt: parsed.savedAt } : null;
  } catch { return null; }
}

/** Returns false when the device refused the copy (private mode, full storage). */
export function writeLocalMinutesDraft(meetingId: string, text: string) {
  try {
    window.localStorage.setItem(keyOf(meetingId), JSON.stringify({ text, savedAt: new Date().toISOString() } satisfies LocalMinutesDraft));
    return true;
  } catch { return false; }
}

export function clearLocalMinutesDraft(meetingId: string) {
  try { window.localStorage.removeItem(keyOf(meetingId)); } catch { /* nothing to clear */ }
}
