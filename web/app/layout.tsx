import type { Metadata } from "next";
import { LiveArchiveProvider } from "@/components/LiveArchiveProvider";
import { SiteFooter } from "@/components/SiteFooter";
import { SiteHeader } from "@/components/SiteHeader";
import { loadBundle } from "@/lib/archive";
import "./globals.css";

const SITE_URL = "https://dry.michellzappa.com";
const DEFAULT_TITLE = "Dry | Covered electric bike saddles in Amsterdam";
const DEFAULT_DESCRIPTION =
  "Electric bikes parked around Amsterdam with plastic supermarket bags pulled over their saddles.";

export const metadata: Metadata = {
  metadataBase: new URL(SITE_URL),
  title: DEFAULT_TITLE,
  description: DEFAULT_DESCRIPTION,
  icons: {
    icon: "/icon.png",
    apple: "/apple-icon.png",
  },
  openGraph: {
    type: "website",
    siteName: "Dry",
    locale: "en_US",
    title: DEFAULT_TITLE,
    description: DEFAULT_DESCRIPTION,
    url: "/",
    images: [
      {
        url: "/og/index.jpg",
        width: 1200,
        height: 630,
        alt: "Dry: Electric bikes in Amsterdam with plastic bags over their saddles",
      },
    ],
  },
  twitter: {
    card: "summary_large_image",
    title: DEFAULT_TITLE,
    description: DEFAULT_DESCRIPTION,
    images: ["/og/index.jpg"],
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
