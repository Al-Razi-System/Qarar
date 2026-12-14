import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";
import { ReturnForCorrectionAction, SubmitterCorrectionPanel, TopicVersionsPanel, versionChanges, type ReturnCorrectionView } from "./topic-return-correction";

const base: ReturnCorrectionView = {
  can_return: true, expected_version: 3, is_submitter: false, topic_updated_at: "2026-12-13T10:00:00Z",
  current: { title_ar: "اعتماد درجات طلبة الماجستير", description: "الطالب: احمد على", attachments: [{ id: "a1", file_name: "كشف.pdf" }] },
  open_correction: null, corrections: [], versions: [],
};

describe("versionChanges", () => {
  it("names each changed place with its text before and after", () => {
    expect(versionChanges(
      { title_ar: "عنوان", description: "الطالب: احمد على", attachments: [{ id: "a1", file_name: "كشف.pdf" }] },
      { title_ar: "عنوان", description: "الطالب: أحمد علي", attachments: [{ id: "a2", file_name: "كشف مصحح.pdf" }] },
    )).toEqual([
      { label: "الوصف", before: "الطالب: احمد على", after: "الطالب: أحمد علي" },
      { label: "المرفقات", before: "حُذف: كشف.pdf", after: "أُضيف: كشف مصحح.pdf" },
    ]);
  });
});

describe("ReturnForCorrectionAction", () => {
  it("returns for a clerical correction only, once the places and the reason are given", async () => {
    const onReturn = vi.fn().mockResolvedValue(undefined);
    render(<ReturnForCorrectionAction view={base} onReturn={onReturn} />);
    await userEvent.click(screen.getByRole("button", { name: "إعادة الموضوع لمقدّمه للتصحيح" }));
    const submit = screen.getByRole("button", { name: "إعادة الموضوع" });
    expect(submit).toBeDisabled();
    expect(screen.getByText("حدد ما يُصحَّح.")).toBeInTheDocument();
    expect(screen.getByRole("radio", { name: /تصحيح شكلي/ })).toBeChecked();
    expect(screen.queryByRole("radio", { name: /تعديل جوهري/ })).not.toBeInTheDocument();
    expect(screen.getByText(/التعديل الجوهري لا يتم هنا/)).toBeInTheDocument();
    await userEvent.click(screen.getByRole("checkbox", { name: "الوصف" }));
    await userEvent.type(screen.getByLabelText("المطلوب تصحيحه"), "تصحيح اسم الطالب حسب الكشف");
    await userEvent.click(submit);
    expect(onReturn).toHaveBeenCalledWith({ kind: "clerical", locations: ["description"], reason: "تصحيح اسم الطالب حسب الكشف" });
  });

  it("keeps the refusal beside the action", async () => {
    render(<ReturnForCorrectionAction view={base} onReturn={vi.fn().mockRejectedValue(new Error("تغيّرت حالة الموضوع؛ حدّث الصفحة ثم أعد المحاولة."))} />);
    await userEvent.click(screen.getByRole("button", { name: "إعادة الموضوع لمقدّمه للتصحيح" }));
    await userEvent.click(screen.getByRole("checkbox", { name: "العنوان" }));
    await userEvent.type(screen.getByLabelText("المطلوب تصحيحه"), "تغيير الطلب ليشمل دفعة أخرى");
    await userEvent.click(screen.getByRole("button", { name: "إعادة الموضوع" }));
    expect(await screen.findByText("تغيّرت حالة الموضوع؛ حدّث الصفحة ثم أعد المحاولة.")).toBeInTheDocument();
  });

  it("says why it is unavailable instead of offering it", () => {
    render(<ReturnForCorrectionAction view={{ ...base, can_return: false, return_unavailable_reason: "الموضوع مدرج في اجتماع لم يُناقَش فيه بعد." }} onReturn={vi.fn()} />);
    expect(screen.queryByRole("button", { name: "إعادة الموضوع لمقدّمه للتصحيح" })).not.toBeInTheDocument();
    expect(screen.getByText(/الموضوع مدرج في اجتماع لم يُناقَش فيه بعد/)).toBeInTheDocument();
  });
});

describe("SubmitterCorrectionPanel", () => {
  const open: ReturnCorrectionView = { ...base, can_return: false, is_submitter: true, open_correction: { id: "c1", kind: "clerical", locations: ["description"], reason: "تصحيح اسم الطالب", requested_at: "2026-12-13T10:00:00Z", from_unit_name_ar: "مجلس الكلية", from_version_no: 1 } };

  it("opens only the places the council named and saves the correction", async () => {
    const onSave = vi.fn().mockResolvedValue(undefined);
    render(<SubmitterCorrectionPanel view={open} attachments={[]} attachmentBusy={false} onSave={onSave} onUpload={vi.fn()} onRemove={vi.fn()} />);
    expect(screen.queryByLabelText("العنوان")).not.toBeInTheDocument();
    expect(screen.queryByLabelText("إرفاق الملف المصحَّح")).not.toBeInTheDocument();
    const save = screen.getByRole("button", { name: "حفظ التصحيح" });
    expect(save).toBeDisabled();
    const description = screen.getByLabelText("الوصف");
    await userEvent.clear(description);
    await userEvent.type(description, "الطالب: أحمد علي");
    await userEvent.click(save);
    expect(onSave).toHaveBeenCalledWith({ titleAr: null, description: "الطالب: أحمد علي" });
    expect(await screen.findByText("حُفظ التصحيح. أعد إرسال الموضوع حين تنتهي.")).toBeInTheDocument();
  });

  it("shows other readers the request without editing", () => {
    render(<SubmitterCorrectionPanel view={{ ...open, is_submitter: false }} attachments={[]} attachmentBusy={false} onSave={vi.fn()} onUpload={vi.fn()} onRemove={vi.fn()} />);
    expect(screen.getByRole("heading", { name: "الموضوع معاد لمقدّمه للتصحيح" })).toBeInTheDocument();
    expect(screen.queryByLabelText("الوصف")).not.toBeInTheDocument();
  });
});

describe("TopicVersionsPanel", () => {
  it("lists each version with what changed from the previous one", () => {
    const versions = [
      { version_no: 1, title_ar: "عنوان", description: "الطالب: احمد على", attachments: [], created_at: "2026-12-13T10:00:00Z" },
      { version_no: 2, title_ar: "عنوان", description: "الطالب: أحمد علي", attachments: [], created_at: "2026-12-13T11:00:00Z" },
    ];
    render(<TopicVersionsPanel versions={versions} view={{ ...base, versions, corrections: [{ id: "c1", kind: "clerical", locations: ["description"], reason: "تصحيح", status: "resubmitted", from_unit_name_ar: "مجلس الكلية", from_version_no: 1, to_version_no: 2 }] }} />);
    expect(screen.getByText("النسخة 2 · تصحيح شكلي بطلب مجلس الكلية")).toBeInTheDocument();
    expect(screen.getByText("الطالب: احمد على")).toBeInTheDocument();
    expect(screen.getByText("الطالب: أحمد علي")).toBeInTheDocument();
  });
});
