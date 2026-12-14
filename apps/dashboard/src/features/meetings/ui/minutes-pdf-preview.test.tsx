import { cleanup, render, screen, waitFor } from "@testing-library/react";
import { afterEach, beforeEach, expect, it, vi } from "vitest";
import { MinutesPdfPreview } from "./minutes-pdf-preview";

beforeEach(() => { URL.createObjectURL = vi.fn(() => "blob:preview"); URL.revokeObjectURL = vi.fn(); });
afterEach(() => { cleanup(); vi.unstubAllGlobals(); });

it("saves the text first, then shows the real draft PDF", async () => {
  const order: string[] = [];
  vi.stubGlobal("fetch", vi.fn(async (url: string) => { order.push(url); return new Response(new Blob(["%PDF"]), { status: 200 }); }));
  render(<MinutesPdfPreview meetingId="m1" prepare={async () => { order.push("save"); return true; }} />);
  const frame = await screen.findByTitle("معاينة المحضر بقالبه الرسمي");
  expect(frame.getAttribute("src")).toContain("blob:preview");
  expect(order).toEqual(["save", "/api/admin/meetings/m1/minutes/pdf?draft=1"]);
  expect(screen.getByText(/كما سيُطبع/)).toBeTruthy();
});

it("says so when the last edits could not be saved, and shows the server's reason on failure", async () => {
  vi.stubGlobal("fetch", vi.fn(async () => new Response(new Blob(["%PDF"]), { status: 200 })));
  const first = render(<MinutesPdfPreview meetingId="m1" prepare={async () => false} />);
  await waitFor(() => expect(screen.getByText(/تعرض آخر نسخة محفوظة/)).toBeTruthy());
  first.unmount();
  vi.stubGlobal("fetch", vi.fn(async () => Response.json({ error: { message: "لا توجد مسودة محفوظة لمعاينتها بعد." } }, { status: 409 })));
  render(<MinutesPdfPreview meetingId="m1" prepare={async () => true} />);
  expect((await screen.findByRole("alert")).textContent).toContain("لا توجد مسودة محفوظة");
});
