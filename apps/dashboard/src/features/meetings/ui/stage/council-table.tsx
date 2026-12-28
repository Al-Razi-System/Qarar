import type { ReactNode } from "react";
import { MemberSeat } from "@/shared/ui/member-seat";
import { cn } from "@/shared/lib/utils";
import type { StageSeat } from "../../model/meeting-stage";

/** Above this many members the seats shrink to the small size so the council still fits around the table. */
export const FULL_SIZE_SEATS = 16;
const SIDES_FROM = 7;
const MAX_SIDE_SEATS = 8;
type Props = { seats: StageSeat[]; children: ReactNode; compact?: boolean; onOpenSeat?: (seat: StageSeat) => void };

/**
 * Who sits where. The chair takes the head of the table with the rapporteur beside, wherever they come in the roster.
 * The other members fill the two long sides and the foot: a small council sits along the foot only, a large one
 * adds up to eight seats on each side so the table keeps the proportions of a real council table at any size.
 */
export function arrangeSeats(seats: StageSeat[]) {
  const chair = seats.find((seat) => seat.chair);
  const rapporteur = seats.find((seat) => seat.rapporteur && seat !== chair);
  const head = [chair, rapporteur].filter((seat): seat is StageSeat => Boolean(seat));
  const rest = seats.filter((seat) => !head.includes(seat));
  const side = rest.length < SIDES_FROM ? 0 : Math.min(MAX_SIDE_SEATS, Math.floor(rest.length / 4));
  return { head, left: rest.slice(0, side), right: rest.slice(side, 2 * side), bottom: rest.slice(2 * side) };
}

export function CouncilTable({ seats, children, compact = false, onOpenSeat }: Props) {
  const small = compact || seats.length > FULL_SIZE_SEATS;
  const { head, left, right, bottom } = arrangeSeats(seats);
  // The table is as tall as the seats beside it, so the edges never crowd each other.
  const sideHeight = `${Math.max(left.length, 2) * (small ? 5.25 : 7)}rem`;
  function row(entries: StageSeat[], vertical = false, headRow = false) {
    if (entries.length === 0) return null;
    return <ul aria-label="أعضاء المجلس" className={cn("m-0 flex list-none p-0", vertical ? "flex-col items-center justify-around gap-2" : headRow ? "items-start justify-center gap-10" : "flex-wrap items-start justify-around gap-2")}>
      {entries.map(seat => <li key={seat.id} className="min-w-0"><MemberSeat name={seat.name} status={seat.status} roleLabel={seat.roleLabel} chair={seat.chair} photoUrl={seat.photoUrl} size={small ? "sm" : "md"} onOpen={onOpenSeat ? () => onOpenSeat(seat) : undefined} /></li>)}
    </ul>;
  }
  const table = <div data-testid="council-table-surface" style={{ minHeight: left.length ? sideHeight : undefined }} className="q-stage grid min-h-64 min-w-0 place-items-center overflow-hidden rounded-[2.5rem] p-4 @md:p-6"><div className="w-full min-w-0" aria-live="polite">{children}</div></div>;
  if (seats.length === 0) return <div className="mx-auto flex w-full min-w-0 flex-col gap-4 p-2">{table}<p className="m-0 text-center text-q-ui text-q-text-2">لم يُسجَّل أعضاء في سجل حضور هذا الاجتماع بعد.</p></div>;
  const sideColumn = small ? "4.5rem" : "7rem";
  return <div data-seats={seats.length} className="mx-auto flex w-full min-w-0 flex-col gap-4 p-2">
    {row(head, false, true)}
    {left.length > 0
      ? <div className="grid items-stretch gap-2" style={{ gridTemplateColumns: `${sideColumn} minmax(0,1fr) ${sideColumn}` }}>{row(left, true)}{table}{row(right, true)}</div>
      : table}
    {row(bottom)}
  </div>;
}
