/**
 * A call from a meeting's live room. `meetingId` names the room so that a
 * successful write tells that room's other screens at once; it grants nothing.
 */
export async function liveMeetingRpc<T>(contract: string, params: Record<string, unknown> = {}, options: { signal?: AbortSignal; meetingId?: string } = {}) {
  const response = await fetch("/api/admin/meetings", {
    method: "POST",
    headers: { "Content-Type": "application/json", ...(options.meetingId ? { "x-qarar-meeting-id": options.meetingId } : {}) },
    body: JSON.stringify({ contract, params }),
    // Read refreshes and mutations are intentionally small. Let the browser
    // finish sending them when the user navigates instead of resetting the
    // Route Handler connection mid-request.
    keepalive: true,
    ...(options.signal ? { signal: options.signal } : {}),
  });
  // A gateway in front of the app answers a slow request with an HTML page, not JSON. Its parser
  // message ("Unexpected token '<'…") must never reach the screen.
  const payload = await response.json().catch(() => null) as { data?: T; error?: { message?: string } } | null;
  if (!response.ok) {
    if (payload?.error?.message) throw new Error(payload.error.message);
    throw new Error(response.status === 502 || response.status === 503 || response.status === 504
      ? "تأخر خادم قرار في الرد، ولم يُتأكد من تنفيذ العملية. أعد تحميل الغرفة ثم حاول مجددًا."
      : "تعذر تنفيذ العملية.");
  }
  if (!payload) throw new Error("تعذر قراءة رد الخادم. أعد تحميل الغرفة.");
  return payload.data as T;
}
