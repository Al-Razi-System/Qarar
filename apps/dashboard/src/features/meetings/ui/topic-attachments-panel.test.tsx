import { render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import type { MeetingTopicAttachment } from "../model/meeting";
import { TopicAttachmentsPanel } from "./topic-attachments-panel";

const file = (extra: Partial<MeetingTopicAttachment> = {}) => ({
  id: "a1", topic_id: "t1", file_name: "تحميل-كتاب-سحر-التمهل-مجانا-PDF-989988115-اسم-طويل-جدا-جدا-جدا.pdf", file_url: "https://x.test/api/files/a1",
  mime_type: "application/pdf", file_size_bytes: 684000, ...extra,
}) as MeetingTopicAttachment;

describe("أزرار مرفق البند", () => {
  it("يظهر زر العرض مع اسم ملف طويل حتى لو كان التنزيل مغلقاً", () => {
    render(<TopicAttachmentsPanel meetingId="m1" attachments={[file({ download_allowed: false })]} onView={vi.fn()} />);
    expect(screen.getByRole("button", { name: /عرض/ })).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /تنزيل/ })).toBeNull();
  });
  it("يظهر العرض والتنزيل معاً عند السماح بالتنزيل", () => {
    render(<TopicAttachmentsPanel meetingId="m1" attachments={[file()]} onView={vi.fn()} />);
    expect(screen.getByRole("button", { name: /عرض/ })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: /تنزيل/ })).toBeInTheDocument();
  });
});
