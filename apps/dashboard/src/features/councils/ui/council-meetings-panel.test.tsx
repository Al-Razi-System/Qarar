// @vitest-environment jsdom
import { cleanup, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";

vi.mock("@/features/meetings/api/meetings-client", () => ({ meetingRpc: vi.fn(async () => ({ items: [] })) }));

import { CouncilMeetingsPanel } from "./council-meetings-panel";
import type { CouncilDetail } from "../model/types";

const plan = { id: "plan-1", recurrence: "monthly", first_meeting_date: "2026-10-07", ends_on: null, meeting_type_name_ar: "اجتماع دوري" };
const detailWith = (meeting_plan: CouncilDetail["meeting_plan"]) => ({ id: "c1", can_create_meeting_plan: true, meeting_plan } as unknown as CouncilDetail);

afterEach(cleanup);
describe("CouncilMeetingsPanel plan state", () => {
  it("يقول إن الخطة المسودة لا تولّد اجتماعات", async () => {
    render(<CouncilMeetingsPanel council={{ id: "c1", status: "active" }} detail={detailWith({ ...plan, status: "draft" })} archived={false} onEditPlan={vi.fn()} />);
    expect(await screen.findByText(/الخطة غير مفعّلة: الخطة محفوظة لكنها لا تولّد اجتماعات/)).toBeVisible();
    expect(screen.getByText("شهرية")).toBeVisible();
  });
  it("لا يحذّر من الخطة النشطة", async () => {
    render(<CouncilMeetingsPanel council={{ id: "c1", status: "active" }} detail={detailWith({ ...plan, status: "active" })} archived={false} onEditPlan={vi.fn()} />);
    expect(await screen.findByText("شهرية")).toBeVisible();
    expect(screen.queryByText(/لا تولّد اجتماعات/)).not.toBeInTheDocument();
  });
});
