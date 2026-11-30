// @vitest-environment jsdom
import { fireEvent, render, screen } from "@testing-library/react";
import { expect, it, vi } from "vitest";
import { FilePicker } from "./file-picker";

it("speaks Arabic instead of the browser's own file wording and names what was chosen", () => {
  const onChange = vi.fn();
  const { rerender } = render(<FilePicker label="اختيار الصورة" accept="image/png" chosen={[]} onChange={onChange} />);
  expect(screen.getByText("اختيار ملف")).toBeVisible();
  expect(screen.getByText("لم يُختر ملف")).toBeVisible();
  const file = new File(["x"], "صورة.png", { type: "image/png" });
  fireEvent.change(screen.getByLabelText("اختيار الصورة"), { target: { files: [file] } });
  expect(onChange).toHaveBeenCalledWith([file]);
  rerender(<FilePicker label="اختيار الصورة" accept="image/png" chosen={[file]} onChange={onChange} />);
  expect(screen.getByText("صورة.png")).toBeVisible();
});
