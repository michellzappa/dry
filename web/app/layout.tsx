import type { Metadata } from "next";
import { LiveArchiveProvider } from "@/components/LiveArchiveProvider";
import { SiteFooter } from "@/components/SiteFooter";
import { SiteHeader } from "@/components/SiteHeader";
import { loadBundle } from "@/lib/archive";
import "./globals.css";

export const metadata: Metadata = {
  title: "Dry | Amsterdam Bicycle Saddle Archive",
  description:
    "A typological photo archive of Amsterdam bicycle saddles wrapped in plastic bags.",
};

export default function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const bundle = loadBundle();

  return (
    <html lang="en">
      <body className="flex min-h-screen flex-col antialiased">
        <LiveArchiveProvider initialBundle={bundle}>
          <SiteHeader />
          <main className="mx-auto w-full max-w-6xl flex-1 px-5 py-8">
            {children}
          </main>
          <SiteFooter />
        </LiveArchiveProvider>
      </body>
    </html>
  );
}
