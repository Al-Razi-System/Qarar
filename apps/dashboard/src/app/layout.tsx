import type { Metadata } from "next";
import localFont from "next/font/local";
import "./globals.css";
import { Providers } from "./providers";

// The university's digital fonts (owner decision, 30 November 2026): Alexandria for the interface and
// headings, Noto Kufi Arabic for long reading text. Both are variable, cover Arabic and Latin, carry the
// OFL licence and are self-hosted, so no page depends on an external font service. Official PDFs and the
// invitation image use Noto Kufi Arabic's static Regular and Bold files until GE SS Two is licensed.
// Both draw Arabic about 10% larger than Readex Pro at the same size (Alexandria's alef is 11% taller
// and its words 6% wider; Noto Kufi's letter bodies are 13% taller). size-adjust brings them back to the
// size the type scale was designed for, so every token keeps its meaning and nothing grows on screen.
// next/font reads its options statically: the value is written out, not taken from a constant.
const qararSans = localFont({
  src: "../assets/fonts/Alexandria-Variable.ttf",
  weight: "100 900",
  variable: "--font-qarar",
  display: "swap",
  declarations: [{ prop: "size-adjust", value: "92%" }],
});
const qararText = localFont({
  src: "../assets/fonts/NotoKufiArabic-Variable.ttf",
  weight: "100 900",
  variable: "--font-qarar-text",
  display: "swap",
  declarations: [{ prop: "size-adjust", value: "92%" }],
});

export const metadata: Metadata = {
  title: {
    default: "قرار | منصة حوكمة المجالس",
    template: "%s | قرار",
  },
  description: "منصة قرار لحوكمة أعمال المجالس واللجان",
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="ar" dir="rtl" className={`${qararSans.variable} ${qararText.variable}`} suppressHydrationWarning>
      <body suppressHydrationWarning>
        <Providers>{children}</Providers>
      </body>
    </html>
  );
}
