import { render } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { Dialog } from "./dialog";

describe("Dialog scroll lock", () => {
  it("يمنع تمرير الصفحة الخلفية أثناء الفتح ويعيده عند الإغلاق", () => {
    document.body.style.overflow = "";
    const first = render(<Dialog title="أ" onClose={() => {}}>x</Dialog>);
    expect(document.body.style.overflow).toBe("hidden");
    const second = render(<Dialog title="ب" onClose={() => {}}>y</Dialog>);
    first.unmount();
    expect(document.body.style.overflow).toBe("hidden");
    second.unmount();
    expect(document.body.style.overflow).toBe("");
  });
});
