import type { Metadata, Viewport } from "next";
import { LiveArchiveProvider } from "@/components/LiveArchiveProvider";
import { SiteFooter } from "@/components/SiteFooter";
import { SiteHeader } from "@/components/SiteHeader";
import { loadBundle } from "@/lib/archive";
import { feedAlternateTypes } from "@/lib/feed";
import siteCopy from "@/lib/site-copy.json";
import "./globals.css";

export const viewport: Viewport = {
  colorScheme: "light dark",
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: "#fafafa" },
    { media: "(prefers-color-scheme: dark)", color: "#0b0b0b" },
  ],
};

export const metadata: Metadata = {
  metadataBase: new URL(siteCopy.siteUrl),
  title: siteCopy.home.title,
  description: siteCopy.home.description,
  authors: [{ name: siteCopy.authorName, url: siteCopy.authorUrl }],
  creator: siteCopy.authorName,
  alternates: {
    types: feedAlternateTypes,
  },
  icons: {
    icon: "/icon.png",
    apple: "/apple-icon.png",
  },
  openGraph: {
    type: "website",
    siteName: siteCopy.siteName,
    locale: "en_US",
    title: siteCopy.home.title,
    description: siteCopy.home.description,
    url: "/",
    images: [
      {
        url: "/og/index.jpg",
        width: 1200,
        height: 630,
        alt: siteCopy.home.ogAlt,
      },
    ],
  },
  twitter: {
    card: "summary_large_image",
    title: siteCopy.home.title,
    description: siteCopy.home.description,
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
      <head>
        <script
          defer
          data-domain={siteCopy.plausibleDomain}
          data-api="/api/event"
          src="/api/script.js"
        />
      </head>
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
