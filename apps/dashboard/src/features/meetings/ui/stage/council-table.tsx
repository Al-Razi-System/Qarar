import type { ReactNode } from "react";
import { MemberSeat } from "@/shared/ui/member-seat";
import { cn } from "@/shared/lib/utils";
import type { StageSeat } from "../../model/meeting-stage";

/** Above this many members the seats shrink to the small size so the council still fits around the table. */
export const FULL_SIZE_SEATS = 16;
/** Three or fewer members sit in one row below the table; four to seven sit along its two long edges. */
const SIDES_FROM = 8;
const MAX_SIDE_SEATS = 8;
type Props = { seats: StageSeat[]; children: ReactNode; compact?: boolean; onOpenSeat?: (seat: StageSeat) => void };

/**
 * How many members sit on each edge of the table. The long edges (top and bottom) take most of the council and the
 * short edges (left and right) the rest, so the table keeps the proportions of a real council table at any size.
 */
export function seatLayout(count: number) {
  if (count <= 3) return { top: 0, side: 0, bottom: count };
  const side = count < SIDES_FROM ? 0 : Math.min(MAX_SIDE_SEATS, Math.floor(count / 5));
  const along = count - 2 * side;
  const top = Math.ceil(along / 2);
  return { top, side, bottom: along - top };
}

export function CouncilTable({ seats, children, compact = false, onOpenSeat }: Props) {
  const small = compact || seats.length > FULL_SIZE_SEATS;
  const layout = seatLayout(seats.length);
  const top = seats.slice(0, layout.top);
  const left = seats.slice(layout.top, layout.top + layout.side);
  const right = seats.slice(layout.top + layout.side, layout.top + 2 * layout.side);
  const bottom = seats.slice(layout.top + 2 * layout.side);
  // The table is as tall as the seats beside it, so the edges never crowd each other.
  const sideHeight = `${Math.max(layout.side, 2) * (small ? 5.25 : 7)}rem`;
  function row(entries: StageSeat[], vertical = false) {
    if (entries.length === 0) return null;
    return <ul aria-label="أعضاء المجلس" className={cn("m-0 flex list-none items-center justify-around gap-2 p-0", vertical ? "flex-col" : "flex-wrap")}>
      {entries.map(seat => <li key={seat.id} className="min-w-0"><MemberSeat name={seat.name} status={seat.status} roleLabel={seat.roleLabel} chair={seat.chair} photoUrl={seat.photoUrl} size={small ? "sm" : "md"} onOpen={onOpenSeat ? () => onOpenSeat(seat) : undefined} /></li>)}
    </ul>;
  }
  const table = <div data-testid="council-table-surface" style={{ minHeight: layout.side ? sideHeight : undefined }} className="q-stage grid min-h-64 min-w-0 place-items-center overflow-hidden rounded-[2.5rem] p-4 @md:p-6"><div className="w-full min-w-0" aria-live="polite">{children}</div></div>;
  if (seats.length === 0) return <div className="mx-auto flex w-full min-w-0 flex-col gap-4 p-2">{table}<p className="m-0 text-center text-q-ui text-q-text-2">لم يُسجَّل أعضاء في سجل حضور هذا الاجتماع بعد.</p></div>;
  const sideColumn = small ? "4.5rem" : "7rem";
  return <div data-seats={seats.length} className="mx-auto flex w-full min-w-0 flex-col gap-4 p-2">
    {layout.top > 0 && row(top)}
    {layout.side > 0
      ? <div className="grid items-stretch gap-2" style={{ gridTemplateColumns: `${sideColumn} minmax(0,1fr) ${sideColumn}` }}>{row(left, true)}{table}{row(right, true)}</div>
      : table}
    {row(bottom)}
  </div>;
}
