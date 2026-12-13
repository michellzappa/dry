import type { Metadata } from "next";
import { AboutStatsClient } from "@/components/AboutStatsClient";
import { PrintWaitlistForm } from "@/components/PrintWaitlistForm";
import { loadTaxonomy } from "@/lib/archive";
import { feedAlternateTypes } from "@/lib/feed";
import siteCopy from "@/lib/site-copy.json";

export const metadata: Metadata = {
  title: siteCopy.about.title,
  description: siteCopy.about.description,
  alternates: {
    types: feedAlternateTypes,
    canonical: "/about",
  },
  openGraph: {
    type: "website",
    siteName: siteCopy.siteName,
    title: siteCopy.about.title,
    description: siteCopy.about.description,
    url: "/about",
    images: [
      {
        url: "/og/about.jpg",
        width: 1200,
        height: 630,
        alt: siteCopy.about.ogAlt,
      },
    ],
  },
  twitter: {
    card: "summary_large_image",
    title: siteCopy.about.title,
    description: siteCopy.about.description,
    images: ["/og/about.jpg"],
  },
};

export default function AboutPage() {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-6">
      <section className="max-w-2xl space-y-4">
        <h1 className="text-2xl font-semibold tracking-tight">
          {siteCopy.about.heading}
        </h1>
        <p className="text-sm leading-relaxed text-[var(--ink-primary)]">
          {siteCopy.about.lead}
        </p>
        <p className="text-sm leading-relaxed text-[var(--ink-muted)]">
          {siteCopy.about.system}
        </p>
        <p className="text-sm">
          <a
            href={siteCopy.about.storyUrl}
            className="underline underline-offset-4 hover:text-[var(--ink-muted)]"
          >
            {siteCopy.about.storyLink}
          </a>
        </p>
        <div className="mono-meta flex flex-wrap items-center gap-4 pt-1 text-xs text-[var(--ink-muted)]">
          <a
            href={siteCopy.authorUrl}
            className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
          >
            {siteCopy.authorName}
          </a>
          <a
            href={siteCopy.instagramUrl}
            target="_blank"
            rel="noopener noreferrer"
            className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
          >
            Instagram ({siteCopy.instagramHandle})
          </a>
          <a
            href={siteCopy.repoUrl}
            className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
          >
            Source on GitHub
          </a>
        </div>
      </section>

      <AboutStatsClient taxonomy={taxonomy} mediaBaseUrl={mediaBaseUrl} />

      <PrintWaitlistForm mediaBaseUrl={mediaBaseUrl} />
    </div>
  );
}
