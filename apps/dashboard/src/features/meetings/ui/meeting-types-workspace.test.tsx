import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { afterEach, expect, it, vi } from "vitest";
import { MeetingTypesWorkspace } from "./meeting-types-workspace";

afterEach(() => vi.unstubAllGlobals());

it("shows each type's kind and creates a type with the kind chosen", async () => {
  const fetchMock = vi.fn(async (_url: string, init?: RequestInit) => {
    const { contract } = JSON.parse(String(init?.body));
    if (contract === "admin_list_meeting_types") return Response.json({ data: { items: [
      { id: "t1", code: "c1", name_ar: "اجتماع حوكمي", is_active: true, kind: "regular", meeting_count: 4, updated_at: "2026-11-30" },
      { id: "t2", code: "extraordinary", name_ar: "اجتماع استثنائي", is_active: true, kind: "extraordinary", meeting_count: 0, updated_at: "2026-11-30" },
    ] } });
    return Response.json({ data: { code: "meeting-type-x", kind: "extraordinary" } });
  });
  vi.stubGlobal("fetch", fetchMock);
  render(<MeetingTypesWorkspace />);
  expect(await screen.findByText("اجتماع حوكمي")).toBeVisible();
  expect(screen.getAllByText("محوكم").length).toBeGreaterThan(0);
  expect(screen.getAllByText("استثنائي").length).toBeGreaterThan(0);
  fireEvent.click(screen.getByRole("button", { name: /إضافة نوع/ }));
  const dialog = await screen.findByRole("dialog");
  fireEvent.change(within(dialog).getByLabelText(/اسم النوع/), { target: { value: "اجتماع طارئ عاجل" } });
  fireEvent.click(within(dialog).getByRole("radio", { name: /استثنائي/ }));
  fireEvent.submit(dialog.querySelector("form")!);
  await waitFor(() => expect(fetchMock.mock.calls.some(([, init]) => JSON.parse(String(init?.body)).contract === "admin_create_meeting_type_v2")).toBe(true));
  const create = fetchMock.mock.calls.find(([, init]) => JSON.parse(String(init?.body)).contract === "admin_create_meeting_type_v2")!;
  expect(JSON.parse(String(create[1]?.body)).params).toMatchObject({ p_name_ar: "اجتماع طارئ عاجل", p_kind: "extraordinary" });
});
