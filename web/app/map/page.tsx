import type { Metadata } from "next";
import { AmsterdamMapClient } from "@/components/AmsterdamMapClient";
import { loadTaxonomy } from "@/lib/archive";
import siteCopy from "@/lib/site-copy.json";

export const metadata: Metadata = {
  title: siteCopy.map.title,
  description: siteCopy.map.description,
  alternates: {
    canonical: "/map",
  },
  openGraph: {
    type: "website",
    siteName: siteCopy.siteName,
    title: siteCopy.map.title,
    description: siteCopy.map.description,
    url: "/map",
    images: [
      {
        url: "/og/map.jpg",
        width: 1200,
        height: 630,
        alt: siteCopy.map.ogAlt,
      },
    ],
  },
  twitter: {
    card: "summary_large_image",
    title: siteCopy.map.title,
    description: siteCopy.map.description,
    images: ["/og/map.jpg"],
  },
};

export default function MapPage() {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-6">
      <section className="space-y-2">
        <p className="mono-meta text-[11px] uppercase tracking-[0.14em] text-[var(--ink-muted)]">
          {siteCopy.home.eyebrow}
        </p>
        <h1 className="text-2xl font-semibold tracking-tight">
          {siteCopy.map.heading}
        </h1>
        <p className="max-w-2xl text-sm text-[var(--ink-muted)]">
          {siteCopy.map.intro}
        </p>
      </section>

      <AmsterdamMapClient taxonomy={taxonomy} mediaBaseUrl={mediaBaseUrl} />
    </div>
  );
}
