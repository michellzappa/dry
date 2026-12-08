import type { Metadata } from "next";
import { ArchiveGridClient } from "@/components/ArchiveGridClient";
import { loadTaxonomy } from "@/lib/archive";
import siteCopy from "@/lib/site-copy.json";

export const metadata: Metadata = {
  title: siteCopy.home.title,
  description: siteCopy.home.description,
  alternates: {
    canonical: "/",
  },
  openGraph: {
    type: "website",
    siteName: siteCopy.siteName,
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

export default function ArchivePage() {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-6">
      <section className="space-y-2 border-b border-[var(--line-hairline)] pb-5">
        <p className="mono-meta text-[11px] uppercase tracking-[0.14em] text-[var(--ink-muted)]">
          {siteCopy.home.eyebrow}
        </p>
        <h1 className="text-2xl font-semibold tracking-tight sm:text-3xl">
          {siteCopy.home.heading}
        </h1>
        <p className="max-w-2xl text-sm leading-relaxed text-[var(--ink-muted)]">
          {siteCopy.home.intro}
        </p>
      </section>

      <ArchiveGridClient taxonomy={taxonomy} mediaBaseUrl={mediaBaseUrl} />
    </div>
  );
}
