import { describe, expect, it, vi } from "vitest";
import { addAgendaItemsInOrder } from "./agenda-bulk-add";

describe("addAgendaItemsInOrder", () => {
  it("adds in the chosen order, keeps going past a failure and reports it with its message", async () => {
    const calls: string[] = [];
    const add = vi.fn(async (id: string) => { calls.push(id); if (id === "b") throw new Error("الموضوع مدرج في اجتماع آخر"); });
    const progress = vi.fn();
    const result = await addAgendaItemsInOrder(["a", "b", "c"], add, (error) => (error as Error).message, progress);
    expect(calls).toEqual(["a", "b", "c"]);
    expect(result).toEqual({ added: ["a", "c"], failed: [{ topicId: "b", message: "الموضوع مدرج في اجتماع آخر" }] });
    expect(progress).toHaveBeenLastCalledWith(3, 3);
  });
  it("does nothing for an empty selection", async () => {
    const add = vi.fn();
    expect(await addAgendaItemsInOrder([], add, String)).toEqual({ added: [], failed: [] });
    expect(add).not.toHaveBeenCalled();
  });
});
