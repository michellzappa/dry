import type { Metadata } from "next";
import Link from "next/link";
import { PrintWaitlistForm } from "@/components/PrintWaitlistForm";
import { feedAlternateTypes } from "@/lib/feed";
import siteCopy from "@/lib/site-copy.json";

export const metadata: Metadata = {
  title: `Print edition | ${siteCopy.siteName}`,
  description: siteCopy.printWaitlist.body,
  alternates: {
    types: feedAlternateTypes,
    canonical: "/print",
  },
  openGraph: {
    type: "website",
    siteName: siteCopy.siteName,
    title: `Print edition | ${siteCopy.siteName}`,
    description: siteCopy.printWaitlist.body,
    url: "/print",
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
    title: `Print edition | ${siteCopy.siteName}`,
    description: siteCopy.printWaitlist.body,
    images: ["/og/index.jpg"],
  },
};

export default function PrintEditionPage() {
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-8">
      <section className="max-w-2xl space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight sm:text-3xl">
          {siteCopy.siteName}, Volume I
        </h1>
        <p className="text-sm leading-relaxed text-[var(--ink-muted)]">
          A numbered first print run of around 100 pages, sequenced from the live street archive with Amsterdam map, field index, and plates grouped by bag origin, direction, and frame scale.
        </p>
      </section>

      <PrintWaitlistForm mediaBaseUrl={mediaBaseUrl} />

      <div className="mono-meta flex flex-wrap items-center gap-4 text-xs text-[var(--ink-muted)]">
        <Link
          href="/"
          className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
        >
          Browse archive
        </Link>
        <Link
          href="/about"
          className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
        >
          About the project
        </Link>
        <a
          href={siteCopy.instagramUrl}
          target="_blank"
          rel="noopener noreferrer"
          className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
        >
          Instagram ({siteCopy.instagramHandle})
        </a>
      </div>
    </div>
  );
}
