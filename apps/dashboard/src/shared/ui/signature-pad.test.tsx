import { render, screen } from "@testing-library/react";
import { expect, it } from "vitest";
import { SignaturePad, SignaturePreview, sameSignature } from "./signature-pad";

it("compares drawings point for point and treats none as empty", () => {
  expect(sameSignature([[[0.1, 0.2], [0.3, 0.4]]], [[[0.1, 0.2], [0.3, 0.4]]])).toBe(true);
  expect(sameSignature([[[0.1, 0.2], [0.3, 0.4]]], [[[0.1, 0.2], [0.3, 0.5]]])).toBe(false);
  expect(sameSignature(null, [])).toBe(true);
});
it("shows a saved drawing as a labelled picture, one line per stroke", () => {
  render(<SignaturePreview label="توقيعك المحفوظ" strokes={[[[0.1, 0.2], [0.3, 0.4]], [[0.5, 0.5]], [[0.6, 0.6], [0.7, 0.7]]]} />);
  expect(screen.getByRole("img", { name: "توقيعك المحفوظ" }).querySelectorAll("polyline")).toHaveLength(2);
});
it("names the drawing box and says how to draw", () => {
  render(<SignaturePad value={[]} onChange={() => undefined} />);
  expect(screen.getByLabelText("مربع رسم التوقيع")).toBeInTheDocument();
  expect(screen.getByText(/ارسم توقيعك بالفأرة أو القلم أو اللمس/)).toBeInTheDocument();
});
