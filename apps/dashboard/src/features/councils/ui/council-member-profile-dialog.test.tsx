// @vitest-environment jsdom
import { cleanup, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, describe, expect, it, vi } from "vitest";
import { CouncilMemberProfileDialog } from "./council-member-profile-dialog";
import type { CouncilMembership } from "../model/types";

const membership: CouncilMembership = { id: "m1", user_id: "u1", full_name_ar: "أ. عبدالرحمن الجماعي", role_id: "r1", role_code: "council_member", role_name_ar: "عضو المجلس", membership_status: "active", start_date: "2026-11-24", end_date: null, updated_at: "2026-11-24", is_effective: true };
const profile = { id: "u1", email: "member@example.test", full_name_ar: "أ. عبدالرحمن الجماعي", full_name_en: "Abdulrahman", mobile: "+966500000000", job_title: "أستاذ مشارك", employee_no: null, status: "active",
  memberships: [{ membership_id: "x", role_name_ar: "عضو", governance_unit_id: "other", governance_unit_name_ar: "مجلس الجامعة", membership_status: "active", start_date: "2026-01-01", end_date: null }] };

afterEach(() => { cleanup(); vi.unstubAllGlobals(); });
describe("CouncilMemberProfileDialog", () => {
  it("يعرض بيانات العضو وأدواره وعضوياته الأخرى", async () => {
    const fetchMock = vi.fn(async () => new Response(JSON.stringify(profile), { status: 200 }));
    vi.stubGlobal("fetch", fetchMock);
    render(<CouncilMemberProfileDialog councilId="c1" memberships={[membership]} onClose={vi.fn()} />);
    expect(screen.getByRole("dialog", { name: "أ. عبدالرحمن الجماعي" })).toBeVisible();
    expect(await screen.findByText("member@example.test")).toBeVisible();
    expect(fetchMock).toHaveBeenCalledWith("/api/admin/users/u1", { cache: "no-store" });
    expect(screen.getByText("+966500000000")).toBeVisible();
    expect(screen.getByText("أستاذ مشارك")).toBeVisible();
    expect(screen.getByText("غير مسجل")).toBeVisible();
    expect(screen.getByText("مجلس الجامعة")).toBeVisible();
    expect(screen.getByText("عضو المجلس")).toBeVisible();
  });
  it("يبقي أدوار المجلس ويعرض الفشل مع إعادة المحاولة داخل النافذة", async () => {
    const fetchMock = vi.fn(async () => new Response(JSON.stringify({ message: "لا تملك الصلاحية المطلوبة لتنفيذ هذه العملية." }), { status: 403 }));
    vi.stubGlobal("fetch", fetchMock);
    render(<CouncilMemberProfileDialog councilId="c1" memberships={[membership]} onClose={vi.fn()} />);
    expect(await screen.findByText("لا تملك الصلاحية المطلوبة لتنفيذ هذه العملية.")).toBeVisible();
    expect(screen.getByText("عضو المجلس")).toBeVisible();
    await userEvent.setup().click(screen.getByRole("button", { name: "إعادة المحاولة" }));
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });
});
