import type { Metadata } from "next";
import { StudioCardsClient } from "@/components/StudioCardsClient";
import { StudioNav } from "@/components/StudioNav";
import { loadTaxonomy } from "@/lib/archive";
import siteCopy from "@/lib/site-copy.json";

export const metadata: Metadata = {
  title: `IG Posts | Studio | ${siteCopy.siteName}`,
  description: "Generate 1080x1350 Instagram typology grid posts from the live archive.",
  robots: { index: false, follow: false },
};

export default function StudioPostsPage() {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-6">
      <StudioNav active="posts" />
      <section className="no-print space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight sm:text-3xl">
          IG Posts
        </h1>
        <p className="max-w-2xl text-sm leading-relaxed text-[var(--ink-muted)]">
          Build 2×2, 3×3, or 4×4 typology grids by theme or filter and export crisp 1080×1350 PNGs for Murmur and @dry.ams.
        </p>
      </section>
      <StudioCardsClient
        taxonomy={taxonomy}
        mediaBaseUrl={mediaBaseUrl}
        mode="post"
      />
    </div>
  );
}
