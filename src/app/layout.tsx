import type { Metadata, Viewport } from "next";
import { GeistMono } from "geist/font/mono";
import { GeistSans } from "geist/font/sans";
import { connection } from "next/server";
import type { ReactNode } from "react";
import { themeScript } from "@/ui/theme-script";
import "@/styles/globals.css";

export const metadata: Metadata = {
  title: { default: "Queue | Northstar", template: "%s | Northstar" },
  description: "Agents prepare the entries. You decide what gets posted.",
};

export const viewport: Viewport = {
  viewportFit: "cover",
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: "#fafafa" },
    { media: "(prefers-color-scheme: dark)", color: "#09090b" },
  ],
};

export default async function RootLayout({ children }: { readonly children: ReactNode }) {
  // Every answer has scripts with a nonce of its own (`src/proxy.ts`), so no page is made ahead of time.
  await connection();
  return (
    // The theme is set by the script below, before React sees the document.
    <html lang="en" className={`${GeistSans.variable} ${GeistMono.variable}`} suppressHydrationWarning>
      <head>
        <script dangerouslySetInnerHTML={{ __html: themeScript }} />
      </head>
      <body>{children}</body>
    </html>
  );
}
