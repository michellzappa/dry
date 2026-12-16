import type { Metadata } from "next";
import { StudioCardsClient } from "@/components/StudioCardsClient";
import { StudioNav } from "@/components/StudioNav";
import { loadTaxonomy } from "@/lib/archive";
import siteCopy from "@/lib/site-copy.json";

export const metadata: Metadata = {
  title: `Prints | Studio | ${siteCopy.siteName}`,
  description: "Build strict 2×2, 3×3 and 4×4 grids as 40×50 cm prints from the live archive.",
  robots: { index: false, follow: false },
};

export default function StudioPrintsPage() {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-6">
      <StudioNav active="prints" />
      <section className="no-print space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight sm:text-3xl">
          Prints
        </h1>
        <p className="max-w-2xl text-sm leading-relaxed text-[var(--ink-muted)]">
          Pick a strict grid: every plate shares the same facing, bag and bike. Exports a 40×50 cm PNG at 300 dpi.
        </p>
      </section>
      <StudioCardsClient
        taxonomy={taxonomy}
        mediaBaseUrl={mediaBaseUrl}
        mode="print"
      />
    </div>
  );
}
