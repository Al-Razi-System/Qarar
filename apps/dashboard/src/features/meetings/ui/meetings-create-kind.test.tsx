import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { afterEach, expect, it, vi } from "vitest";

const rpc = vi.hoisted(() => vi.fn());
vi.mock("next/navigation", () => ({ useRouter: () => ({ push: vi.fn(), replace: vi.fn(), refresh: vi.fn() }) }));
vi.mock("../api/meetings-client", async (importOriginal) => ({ ...(await importOriginal<typeof import("../api/meetings-client")>()), meetingRpc: rpc }));

import { MeetingsWorkspace } from "./meetings-workspace";

afterEach(() => vi.clearAllMocks());

function serve() {
  rpc.mockImplementation((contract: string) => {
    if (contract === "get_sprint02_form_options") return Promise.resolve({
      meeting_units: [{ id: "u1", name_ar: "مجلس الأمناء", status: "active" }],
      meeting_types: [{ id: "t-regular", name_ar: "اجتماع حوكمي", kind: "regular" }, { id: "t-extra", name_ar: "اجتماع استثنائي", kind: "extraordinary" }],
    });
    if (contract === "save_meeting_with_quorum_v2") return Promise.resolve({ id: "m-new" });
    if (contract === "list_meeting_series") return Promise.resolve([]);
    if (contract === "search_meetings_v2") return Promise.resolve({ items: [], total: 0 });
    return Promise.resolve({});
  });
}

it("asks for the meeting's kind instead of the retired agenda governance, and an emergency reason for an extraordinary one", async () => {
  serve();
  render(<MeetingsWorkspace />);
  fireEvent.click(await screen.findByRole("button", { name: /إنشاء اجتماع/ }));
  const dialog = await screen.findByRole("dialog", { name: /إنشاء اجتماع جديد/ });
  await waitFor(() => expect(within(dialog).getByRole("radio", { name: /اجتماع محوكم/ })).toBeChecked());
  expect(within(dialog).queryByText("حوكمة جدول الأعمال")).not.toBeInTheDocument();
  expect(within(dialog).queryByText(/اجتماع غير محكوم/)).not.toBeInTheDocument();

  fireEvent.click(within(dialog).getByRole("radio", { name: /اجتماع استثنائي/ }));
  expect(within(dialog).queryByText("تفعيل التكرار التلقائي")).not.toBeInTheDocument();
  fireEvent.change(within(dialog).getByLabelText(/سبب الانعقاد الطارئ/), { target: { value: "قرار عاجل لا يحتمل انتظار الدورة" } });
  fireEvent.change(within(dialog).getByLabelText(/المجلس أو الجهة/), { target: { value: "u1" } });
  fireEvent.change(within(dialog).getByLabelText(/عنوان الاجتماع/), { target: { value: "اجتماع طارئ لمجلس الأمناء" } });
  fireEvent.change(within(dialog).getByLabelText(/التاريخ/), { target: { value: "2026-12-03" } });
  fireEvent.submit(dialog.querySelector("form")!);

  await waitFor(() => expect(rpc).toHaveBeenCalledWith("save_meeting_with_quorum_v2", expect.objectContaining({ p_action: "create" })));
  const call = rpc.mock.calls.find(([contract]) => contract === "save_meeting_with_quorum_v2")!;
  expect(call[1].p_values).toMatchObject({ p_meeting_type_id: "t-extra", p_extraordinary_reason: "قرار عاجل لا يحتمل انتظار الدورة" });
  expect(call[1].p_values).not.toHaveProperty("p_governance_mode");
});
