import type { Meta, StoryObj } from "@storybook/nextjs-vite";
import type { StageSeat } from "../../model/meeting-stage";
import { CouncilTable } from "./council-table";

/** The table follows the number of members: one row for a few, the two long edges, then the short edges as well. */
const meta: Meta<typeof CouncilTable> = { title: "الاجتماعات/طاولة المجلس", component: CouncilTable };
export default meta;
type Story = StoryObj<typeof CouncilTable>;

function seats(count: number): StageSeat[] {
  return Array.from({ length: count }, (_, index) => ({
    id: `s${index}`, name: `د. عضو ${index + 1}`, status: index % 7 === 6 ? "absent" : "present", chair: index === 4, rapporteur: index === 2, roleLabel: index === 4 ? "الرئيس" : index === 2 ? "المقرر" : undefined,
  })) as StageSeat[];
}
const centre = <p className="m-0 text-center text-q-h3 font-bold">تثبيت الحضور</p>;
export const ثلاثة: Story = { args: { seats: seats(3), children: centre } };
export const ستة: Story = { args: { seats: seats(6), children: centre } };
export const اثنا_عشر: Story = { args: { seats: seats(12), children: centre } };
export const اثنان_وعشرون: Story = { args: { seats: seats(22), children: centre } };
export const أربعون: Story = { args: { seats: seats(40), children: centre } };
/** Long titled names wrap to a second line instead of losing the family name. */
const longNames = ["أ.م.د. عبدالرحمن الشميري", "د. إبراهيم محمد لطف الله", "أ. سالم", "عبدالفتاح القرص"];
const titled = (count: number) => seats(count).map((seat, index) => ({ ...seat, name: longNames[index % longNames.length] }));
export const ألقاب_طويلة: Story = { args: { seats: titled(13), children: centre } };
export const ألقاب_مجلس_كبير: Story = { args: { seats: titled(22), children: centre } };
