import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { VoteResultPanel } from "./vote-result-panel";

describe("VoteResultPanel", () => {
  it("shows the final status and chair tie-break rationale", () => {
    render(<VoteResultPanel round={{
      id: "round-1",
      agenda_item_id: "agenda-1",
      status: "closed",
      result: "approved",
      approve_count: 3,
      reject_count: 3,
      abstain_count: 2,
      votes_cast_count: 8,
      eligible_voter_count: 8,
      tie_break_applied: true,
      chair_vote: "approve",
    }} />);

    expect(screen.getByText("الحالة النهائية: موافقة")).toBeInTheDocument();
    expect(screen.getByText(/تعادلت أصوات الموافقة والرفض \(3 مقابل 3\)/)).toBeInTheDocument();
    expect(screen.getByText(/صوت رئيس المجلس «موافق»/)).toBeInTheDocument();
  });

  it("shows a chair-declared consensus by name and reason, never as zero votes", () => {
    render(<VoteResultPanel round={{
      id: "round-2", agenda_item_id: "a", status: "closed", result: "approved", resolution_method: "chair_unanimous",
      approve_count: undefined, unanimity_present_count: 5, unanimity_reason: "وافق جميع الحاضرين",
      unanimity_declared_by_name_ar: "د. الرئيس",
    }} />);
    expect(screen.getByText("الحالة النهائية: موافقة بالإجماع")).toBeInTheDocument();
    expect(screen.getByText(/د\. الرئيس/)).toBeInTheDocument();
    expect(screen.getByText(/وافق جميع الحاضرين/)).toBeInTheDocument();
    expect(screen.getByText(/5/)).toBeInTheDocument();
    expect(screen.queryByText("غير موافق")).not.toBeInTheDocument();
  });
  it("shows a unanimous rejection declared by the chair", () => {
    render(<VoteResultPanel round={{
      id: "round-3", agenda_item_id: "a", status: "closed", result: "rejected", resolution_method: "chair_unanimous",
      unanimity_present_count: 4, unanimity_reason: "رفض جميع الحاضرين", unanimity_declared_by_name_ar: "د. الرئيس",
    }} />);
    expect(screen.getByText("الحالة النهائية: رفض بالإجماع")).toBeInTheDocument();
    expect(screen.getByText(/رفض جميع الحاضرين/)).toBeInTheDocument();
  });
});
