import { fireEvent, render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { ControlDock } from "./control-dock";

describe("stage-specific chair controls", () => {
  it("shows only the next step; alternatives remain accessible and completion waits", () => {
    const action = vi.fn();
    render(<ControlDock item={null} actions={[{ kind: "end", label: "إنهاء المناقشة" }, { kind: "refer", label: "إحالة البند" }]} note={null} busy={false} blockers={["استكمال التصويت"]} onAction={action} onComplete={vi.fn()} />);
    expect(screen.getByRole("button", { name: "إنهاء المناقشة" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "إحالة البند" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "إنهاء الجلسة والانتقال إلى إعداد المحضر" })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "خيارات أخرى للبند" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "إحالة البند" }));
    expect(action).toHaveBeenCalledWith(expect.objectContaining({ kind: "refer" }));
  });

  it("shows the two ways to settle a discussed item side by side, the consensus disabled with its reason beside it", () => {
    const action = vi.fn();
    const { rerender } = render(<ControlDock item={null} actions={[{ kind: "open_round", label: "فتح التصويت للأعضاء" }, { kind: "declare_unanimous", label: "تسجيل قرار بالإجماع" }]} note={null} busy={false} blockers={[]} onAction={action} onComplete={vi.fn()} />);
    expect(screen.getByRole("button", { name: "فتح التصويت للأعضاء" })).toBeEnabled();
    fireEvent.click(screen.getByRole("button", { name: "تسجيل قرار بالإجماع" }));
    expect(action).toHaveBeenCalledWith(expect.objectContaining({ kind: "declare_unanimous" }));
    rerender(<ControlDock item={null} actions={[{ kind: "open_round", label: "فتح التصويت للأعضاء", disabledReason: "النصاب غير مكتمل." }, { kind: "declare_unanimous", label: "تسجيل قرار بالإجماع", disabledReason: "النصاب غير مكتمل." }]} note={null} busy={false} blockers={[]} onAction={action} onComplete={vi.fn()} />);
    expect(screen.getByRole("button", { name: "تسجيل قرار بالإجماع" })).toBeDisabled();
    expect(screen.getByText("النصاب غير مكتمل.")).toBeInTheDocument();
  });
});
