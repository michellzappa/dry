import type { Metadata } from "next";
import { StudioCardsClient } from "@/components/StudioCardsClient";
import { StudioNav } from "@/components/StudioNav";
import { loadTaxonomy } from "@/lib/archive";
import siteCopy from "@/lib/site-copy.json";

export const metadata: Metadata = {
  title: `Postcards | Studio | ${siteCopy.siteName}`,
  description: "Generate themed A6 print postcards (front and Swiss QR back) from the live archive.",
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
          Postcards
        </h1>
        <p className="max-w-2xl text-sm leading-relaxed text-[var(--ink-muted)]">
          Pick a typology theme or filter to build themed 2×2, 3×3, or 4×4 A6 postcards with a Swiss back and QR code to dry.amsterdam.
        </p>
      </section>
      <StudioCardsClient
        taxonomy={taxonomy}
        mediaBaseUrl={mediaBaseUrl}
        mode="postcard"
      />
    </div>
  );
}
