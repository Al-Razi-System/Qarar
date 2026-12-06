import { describe, expect, it } from "vitest";
import { arrangeSeats } from "./council-table";
import type { StageSeat } from "../../model/meeting-stage";

function seats(count: number, officers = true): StageSeat[] {
  return Array.from({ length: count }, (_, index) => ({
    id: `s${index}`, userId: `u${index}`, name: `عضو ${index}`, status: "present", chair: officers && index === 3, rapporteur: officers && index === 5,
  })) as StageSeat[];
}

describe("arrangeSeats", () => {
  it("seats every member exactly once for any council size from 0 to 60", () => {
    for (let count = 0; count <= 60; count += 1) {
      for (const officers of [true, false]) {
        const { head, left, right, bottom } = arrangeSeats(seats(count, officers));
        const all = [...head, ...left, ...right, ...bottom];
        expect(all).toHaveLength(count);
        expect(new Set(all.map((seat) => seat.id)).size).toBe(count);
      }
    }
  });
  it("puts the chair at the head of the table with the rapporteur beside, wherever they come in the roster", () => {
    const { head, bottom } = arrangeSeats(seats(12));
    expect(head.map((seat) => seat.id)).toEqual(["s3", "s5"]);
    expect(bottom.every((seat) => !seat.chair && !seat.rapporteur)).toBe(true);
  });
  it("seats a rapporteur alone at the head when there is no chair, and nobody there when there are no officers", () => {
    const only = seats(8).map((seat) => ({ ...seat, chair: false }));
    expect(arrangeSeats(only).head.map((seat) => seat.id)).toEqual(["s5"]);
    expect(arrangeSeats(seats(8, false)).head).toEqual([]);
  });
  it("keeps a small council on the long edge and gives a large one short edges that stay within their limit", () => {
    expect(arrangeSeats(seats(6)).left).toHaveLength(0);
    const large = arrangeSeats(seats(40));
    expect(large.left.length).toBeGreaterThan(0);
    expect(large.left.length).toBeLessThanOrEqual(8);
    expect(Math.abs(large.left.length - large.right.length)).toBeLessThanOrEqual(0);
  });
});
