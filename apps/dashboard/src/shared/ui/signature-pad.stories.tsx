import type { Meta, StoryObj } from "@storybook/nextjs-vite";
import { useState } from "react";
import { SignaturePad, SignaturePreview, type SignatureStrokes } from "./signature-pad";
const sample: SignatureStrokes = [[[0.15, 0.6], [0.3, 0.3], [0.45, 0.65], [0.6, 0.35], [0.8, 0.55]], [[0.2, 0.75], [0.8, 0.72]]];
function Demo() { const [value, setValue] = useState<SignatureStrokes>(sample); return <div className="grid max-w-xl gap-6"><SignaturePad value={value} onChange={setValue} /><SignaturePreview strokes={value} label="معاينة التوقيع" /></div>; }
const meta = { title: "المعايير/مربع التوقيع", component: Demo } satisfies Meta<typeof Demo>;
export default meta;
type Story = StoryObj<typeof meta>;
export const Light: Story = {};
export const Dark: Story = { decorators: [(Story) => <div data-theme="dark" className="bg-q-bg p-8"><Story /></div>] };
