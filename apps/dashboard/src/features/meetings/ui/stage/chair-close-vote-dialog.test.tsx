import { fireEvent, render, screen } from "@testing-library/react";
import { expect, it, vi } from "vitest";
import { ChairCloseVoteDialog } from "./chair-close-vote-dialog";

const waiting = [{ user_id: "u3", full_name_ar: "العضو الثالث" }, { user_id: "u4", full_name_ar: "العضو الرابع" }];

it("lets the chair set a vote for each member who did not vote, requires a reason, and sends every choice", async () => {
  const onSubmit = vi.fn().mockResolvedValue(true);
  render(<ChairCloseVoteDialog topicTitle="خطة البرنامج" votedCount={7} waiting={waiting} busy={false} onClose={vi.fn()} onSubmit={onSubmit} />);
  expect(screen.getByText(/صوّت 7 من الأعضاء على «خطة البرنامج»، ولم يصوّت 2/)).toBeInTheDocument();
  expect(screen.getByLabelText("صوت العضو الثالث")).toHaveValue("none");
  fireEvent.click(screen.getByRole("button", { name: "ممتنع" }));
  fireEvent.change(screen.getByLabelText("صوت العضو الرابع"), { target: { value: "approve" } });
  const close = screen.getByRole("button", { name: "إغلاق التصويت واحتساب النتيجة" });
  fireEvent.change(screen.getByLabelText("سبب إغلاق التصويت قبل اكتمال الأصوات"), { target: { value: "قصير" } });
  expect(close).toBeDisabled();
  fireEvent.change(screen.getByLabelText("سبب إغلاق التصويت قبل اكتمال الأصوات"), { target: { value: "غادر بعض الأعضاء القاعة" } });
  fireEvent.click(close);
  expect(onSubmit).toHaveBeenCalledWith("غادر بعض الأعضاء القاعة", [{ user_id: "u3", vote: "abstain" }, { user_id: "u4", vote: "approve" }]);
});

it("keeps the server's refusal beside the action", () => {
  render(<ChairCloseVoteDialog topicTitle="خطة" votedCount={1} waiting={waiting} busy={false} error="إغلاق التصويت قبل اكتمال الأصوات من اختصاص رئيس المجلس." onClose={vi.fn()} onSubmit={vi.fn()} />);
  expect(screen.getByText("إغلاق التصويت قبل اكتمال الأصوات من اختصاص رئيس المجلس.")).toBeInTheDocument();
});
