import { describe, expect, it } from "vitest";
import { fullRhythm, outcomeCaption, rhythmSentence, type CouncilRow, type SessionRow } from "./performance";

const sessions = (extra: Partial<CouncilRow["sessions"]> = {}): CouncilRow["sessions"] =>
  ({ on_time: 2, late: 0, missed: 0, overdue: 0, upcoming: 0, cancelled: 0, due: 2, ...extra });
const row = (id: string, outcome: SessionRow["outcome"]) =>
  ({ meeting_id: id, title_ar: id, sequence_no: 1, planned_on: "2026-10-01", due_on: "2026-10-07", scheduled_on: "2026-10-05",
    held_on: "2026-10-05", status: "closed", outcome, late_days: 0, present: 3, recorded: 5 }) as SessionRow;

describe("extraordinary meetings in the follow-up centre", () => {
  it("are said apart from the plan cycle's rhythm", () => {
    expect(rhythmSentence(sessions(), [])).toBe("كل الجلسات في موعدها");
    expect(rhythmSentence(sessions({ extraordinary: 1 }), [])).toBe("كل الجلسات في موعدها، وعقد اجتماعًا استثنائيًا خارج الدورة");
    expect(rhythmSentence(sessions({ extraordinary: 3 }), [])).toMatch(/3 اجتماعات استثنائية خارج الدورة$/);
  });
  it("are left out of the rhythm dots and named in the sessions list", () => {
    expect(fullRhythm([row("regular", "on_time"), row("emergency", "extraordinary")]).map((dot) => dot.key)).toEqual(["regular"]);
    expect(outcomeCaption(row("emergency", "extraordinary"))).toBe("اجتماع استثنائي خارج الدورة");
  });
});
