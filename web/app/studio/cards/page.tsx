import type { Metadata } from "next";
import { StudioCardsClient } from "@/components/StudioCardsClient";
import { StudioNav } from "@/components/StudioNav";
import { loadTaxonomy } from "@/lib/archive";
import siteCopy from "@/lib/site-copy.json";

export const metadata: Metadata = {
  title: `Cards & Grids | Studio | ${siteCopy.siteName}`,
  description: "Generate A6 postcards and 1080x1350 Instagram typology grids from the live archive.",
  robots: { index: false, follow: false },
};

export default function StudioCardsPage() {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-6">
      <StudioNav active="cards" />
      <section className="no-print space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight sm:text-3xl">
          Cards &amp; Grids
        </h1>
        <p className="max-w-2xl text-sm leading-relaxed text-[var(--ink-muted)]">
          Build 2×2, 3×3, or 4×4 typology walls from any filter. Export print-ready A6 postcards (front and back) or 1080×1350 PNGs for Murmur and Instagram.
        </p>
      </section>
      <StudioCardsClient taxonomy={taxonomy} mediaBaseUrl={mediaBaseUrl} />
    </div>
  );
}
