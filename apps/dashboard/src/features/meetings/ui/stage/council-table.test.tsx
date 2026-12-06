import { describe, expect, it } from "vitest";
import { seatLayout } from "./council-table";

describe("seatLayout", () => {
  it("places every member exactly once for any council size from 0 to 60", () => {
    for (let count = 0; count <= 60; count += 1) {
      const { top, side, bottom } = seatLayout(count);
      expect(top + 2 * side + bottom).toBe(count);
      expect(Math.abs(top - bottom)).toBeLessThanOrEqual(count <= 3 ? count : 1);
    }
  });
  it("keeps a small council on the long edges and grows the short edges with a large one", () => {
    expect(seatLayout(3)).toEqual({ top: 0, side: 0, bottom: 3 });
    expect(seatLayout(6).side).toBe(0);
    expect(seatLayout(10).side).toBeGreaterThan(0);
    expect(seatLayout(60).side).toBeLessThanOrEqual(8);
  });
});
