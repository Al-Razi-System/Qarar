import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import type { VotingRound } from "../../model/live-meeting";
import type { StagePhase } from "../../model/meeting-stage";
import { StageCenter } from "./stage-center";

const item = { id: "i1", title_ar: "بند", agenda_status: "discussed" } as never;
function phase(round: Partial<VotingRound>): StagePhase {
  return { kind: "result", item, round: { id: "r1", ...round } as VotingRound };
}

describe("نتيجة التصويت في مركز الطاولة", () => {
  it("تُسمّى موافقة بالإجماع عند إعلان الرئيس", () => {
    render(<StageCenter phase={phase({ result: "approved", resolution_method: "chair_unanimous" })} />);
    expect(screen.getByText("موافقة بالإجماع")).toBeInTheDocument();
  });
  it("تُسمّى رفضاً بالإجماع عند إعلان الرئيس", () => {
    render(<StageCenter phase={phase({ result: "rejected", resolution_method: "chair_unanimous" })} />);
    expect(screen.getByText("رفض بالإجماع")).toBeInTheDocument();
  });
  it("تبقى موافقة عادية عند التصويت", () => {
    render(<StageCenter phase={phase({ result: "approved", resolution_method: "member_vote", approve_count: 3 })} />);
    expect(screen.getByText("موافقة")).toBeInTheDocument();
  });
});
