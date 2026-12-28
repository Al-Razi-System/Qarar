"use client";

import type { MeetingBroadcast } from "../../model/live-meeting";

type Props = {
  broadcast: MeetingBroadcast;
  /** Why the last broadcast change failed, for the viewer. */
  error?: string | null;
};

const controllerName = { chair: "رئيس المجلس", rapporteur: "مقرر المجلس" } as const;

/** Whose choices the council's screens show. The chair and the rapporteur steer them together; everyone else follows. */
export function BroadcastBar({ broadcast, error }: Props) {
  return (
    <section aria-label="بث الجلسة" className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1 bg-q-surface-2 px-3 py-1.5 font-sans text-q-text">
      <p className="m-0 flex items-start gap-2 text-q-caption font-bold" role="status">
        <span aria-hidden="true" className="q-live-dot mt-1.5 inline-block h-2 w-2 shrink-0 rounded-full bg-q-live" />
        {broadcast.viewer_controls
          ? "يتحكم رئيس المجلس ومقرره في البث معاً، وتتبع شاشات الأعضاء ما يختاره أيٌّ منكما."
          : `تتابع شاشة ${controllerName[broadcast.controller_role]}.`}
      </p>
      {error && <span role="alert" className="text-q-caption font-bold text-q-danger">{error}</span>}
    </section>
  );
}
