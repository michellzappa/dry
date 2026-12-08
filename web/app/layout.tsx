import type { Metadata } from "next";
import { LiveArchiveProvider } from "@/components/LiveArchiveProvider";
import { SiteFooter } from "@/components/SiteFooter";
import { SiteHeader } from "@/components/SiteHeader";
import { loadBundle } from "@/lib/archive";
import "./globals.css";

export const metadata: Metadata = {
  title: "Dry | Amsterdam electric bike saddles",
  description:
    "Electric bikes in Amsterdam, like VanMoofs, with plastic bags over their saddles.",
  icons: {
    icon: "/icon.png",
    apple: "/apple-icon.png",
  },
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
