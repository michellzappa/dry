import type { Metadata } from "next";
import { AmsterdamMapClient } from "@/components/AmsterdamMapClient";
import { loadTaxonomy } from "@/lib/archive";

const TITLE = "Map | Dry";
const DESCRIPTION = "Mostly central Amsterdam, mapped from wherever I walk.";

export const metadata: Metadata = {
  title: TITLE,
  description: DESCRIPTION,
  alternates: {
    canonical: "/map",
  },
  openGraph: {
    type: "website",
    siteName: "Dry",
    title: TITLE,
    description: DESCRIPTION,
    url: "/map",
    images: [
      {
        url: "/og/map.jpg",
        width: 1200,
        height: 630,
        alt: "Amsterdam map of electric bike saddle sightings in Dry",
      },
    ],
  },
  twitter: {
    card: "summary_large_image",
    title: TITLE,
    description: DESCRIPTION,
    images: ["/og/map.jpg"],
  },
};

export default function MapPage() {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-6">
      <section className="space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight">
          Amsterdam map
        </h1>
        <p className="max-w-2xl text-sm text-[var(--ink-muted)]">
          Mostly central Amsterdam, mapped from wherever I walk.
        </p>
      </section>

      <AmsterdamMapClient taxonomy={taxonomy} mediaBaseUrl={mediaBaseUrl} />
    </div>
  );
}
