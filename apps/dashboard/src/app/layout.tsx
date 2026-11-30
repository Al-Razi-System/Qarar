import type { Metadata } from "next";
import localFont from "next/font/local";
import "./globals.css";
import { Providers } from "./providers";

// The university's digital fonts (owner decision, 30 November 2026): Alexandria for the interface and
// headings, Noto Kufi Arabic for long reading text. Both are variable, cover Arabic and Latin, carry the
// OFL licence and are self-hosted, so no page depends on an external font service. Official PDFs and the
// invitation image use Noto Kufi Arabic's static Regular and Bold files until GE SS Two is licensed.
const qararSans = localFont({
  src: "../assets/fonts/Alexandria-Variable.ttf",
  weight: "100 900",
  variable: "--font-qarar",
  display: "swap",
});
const qararText = localFont({
  src: "../assets/fonts/NotoKufiArabic-Variable.ttf",
  weight: "100 900",
  variable: "--font-qarar-text",
  display: "swap",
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
