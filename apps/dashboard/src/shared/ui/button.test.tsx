// @vitest-environment jsdom
import { render, screen } from "@testing-library/react";
import { expect, it } from "vitest";
import { Button } from "./button";

it("never grows wider than its container, so a long label wraps instead of pushing the page sideways", () => {
  render(<Button>عرض تفاصيل الموضوع وقراراته السابقة</Button>);
  expect(screen.getByRole("button").className).toMatch(/\bmax-w-full\b/);
});
