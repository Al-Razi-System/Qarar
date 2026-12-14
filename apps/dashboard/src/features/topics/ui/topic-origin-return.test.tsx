import { render, screen } from "@testing-library/react";
import { expect, it } from "vitest";
import { asTopicOriginReturn, TopicOriginReturnNotice } from "./topic-origin-return";

const returned = asTopicOriginReturn({
  returned: true, reason: "مخالف لشروط اعتماد البرامج", returned_at: "2026-12-14T08:00:00Z", returned_from_unit_name_ar: "مجلس الجامعة",
  origin_unit_name_ar: "مجلس القسم", passed_unit_names: ["مجلس الكلية", "مجلس القسم"], replaced_by_topic_id: null, replaced_by_topic_no: null,
  can_resubmit: true, prefill: null, replaces_topic_id: null, replaces_topic_no: null, replaces_reason: null,
});

it("tells the submitter why the topic came back, where it passed, and offers to submit it again", () => {
  render(<TopicOriginReturnNotice topicId="t1" view={returned} />);
  expect(screen.getByText(/أعاد مجلس الجامعة هذا الموضوع/)).toBeInTheDocument();
  expect(screen.getByText(/مخالف لشروط اعتماد البرامج/)).toBeInTheDocument();
  expect(screen.getByText(/نزل عبر: مجلس الكلية، ثم مجلس القسم/)).toBeInTheDocument();
  expect(screen.getByRole("link", { name: /تقديمه من جديد كموضوع جديد/ })).toHaveAttribute("href", "/admin/topics/new?replaces=t1");
});

it("points a replaced topic to its replacement, without offering to submit again", () => {
  render(<TopicOriginReturnNotice topicId="t1" view={{ ...returned!, can_resubmit: false, replaced_by_topic_id: "t2", replaced_by_topic_no: "TOP-2" }} />);
  expect(screen.getByRole("link", { name: /قُدِّم بديلاً عنه الموضوع TOP-2/ })).toHaveAttribute("href", "/admin/topics/t2");
  expect(screen.queryByRole("link", { name: /تقديمه من جديد/ })).not.toBeInTheDocument();
});

it("shows nothing for a topic that was never returned, and names the topic a replacement stands for", () => {
  const { container, rerender } = render(<TopicOriginReturnNotice topicId="t2" view={asTopicOriginReturn({ returned: false, passed_unit_names: [] })} />);
  expect(container).toBeEmptyDOMElement();
  rerender(<TopicOriginReturnNotice topicId="t2" view={asTopicOriginReturn({ returned: false, passed_unit_names: [], replaces_topic_id: "t1", replaces_topic_no: "TOP-1", replaces_reason: "مخالف" })} />);
  expect(screen.getByRole("link", { name: "TOP-1" })).toHaveAttribute("href", "/admin/topics/t1");
});
