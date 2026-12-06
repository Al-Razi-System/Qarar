import { fireEvent, render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it } from "vitest";
import { FileViewer } from "./file-viewer";

const pdf = { fileName: "محضر.pdf", mimeType: "application/pdf", sizeLabel: "1.2 ميجابايت", src: "/f?disposition=inline", downloadUrl: "/f" };
const image = { ...pdf, fileName: "محضر.png", mimeType: "image/png" };
const docx = { ...pdf, fileName: "محضر.docx", mimeType: "application/vnd.openxmlformats-officedocument.wordprocessingml.document" };

describe("FileViewer", () => {
  it("shows a PDF in the browser's own viewer with its page and zoom controls, and offers download", () => {
    render(<FileViewer {...pdf} />);
    const frame = screen.getByTitle("معاينة محضر.pdf") as HTMLIFrameElement;
    expect(frame.getAttribute("src")).toContain("/f?disposition=inline#");
    expect(frame.getAttribute("src")).toContain("toolbar=1");
    expect(screen.getByRole("link", { name: "تنزيل الملف" }).getAttribute("href")).toBe("/f");
  });
  it("zooms an image in steps, resets and fits it, within limits", async () => {
    const user = userEvent.setup();
    render(<FileViewer {...image} />);
    const zoom = () => screen.getByTestId("zoom-level").textContent;
    expect(zoom()).toBe("100٪");
    await user.click(screen.getByRole("button", { name: "تكبير" }));
    expect(zoom()).toBe("125٪");
    await user.click(screen.getByRole("button", { name: "تصغير" }));
    await user.click(screen.getByRole("button", { name: "تصغير" }));
    expect(zoom()).toBe("75٪");
    for (let i = 0; i < 20; i += 1) await user.click(screen.getByRole("button", { name: "تكبير" }));
    expect(zoom()).toBe("400٪");
    expect((screen.getByRole("button", { name: "تكبير" }) as HTMLButtonElement).disabled).toBe(true);
    await user.click(screen.getByRole("button", { name: "حجم الصورة الأصلي" }));
    expect(zoom()).toBe("100٪");
  });
  it("zooms an image with Ctrl and the wheel, and with the + and - keys", () => {
    render(<FileViewer {...image} />);
    const area = screen.getByRole("group", { name: "معاينة محضر.png" });
    fireEvent.wheel(area, { deltaY: -100, ctrlKey: true });
    expect(screen.getByTestId("zoom-level").textContent).toBe("125٪");
    fireEvent.keyDown(area, { key: "-" });
    expect(screen.getByTestId("zoom-level").textContent).toBe("100٪");
  });
  it("opens full screen in a dialog and closes it", async () => {
    const user = userEvent.setup();
    render(<FileViewer {...pdf} />);
    await user.click(screen.getByRole("button", { name: "ملء الشاشة" }));
    const dialog = screen.getByRole("dialog");
    expect(within(dialog).getByTitle("معاينة محضر.pdf")).toBeTruthy();
    await user.click(within(dialog).getByRole("button", { name: "إغلاق" }));
    expect(screen.queryByRole("dialog")).toBeNull();
  });
  it("says a Word file cannot be previewed and offers it for download", () => {
    render(<FileViewer {...docx} />);
    expect(screen.getByText(/لا تُعاين ملفات Word/)).toBeTruthy();
    expect(screen.getByRole("link", { name: "تنزيل الملف" })).toBeTruthy();
    expect(screen.queryByRole("button", { name: "ملء الشاشة" })).toBeNull();
  });
});
