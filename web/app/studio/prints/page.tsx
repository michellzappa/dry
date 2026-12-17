import type { Metadata } from "next";
import { StudioCardsClient } from "@/components/StudioCardsClient";
import { StudioNav } from "@/components/StudioNav";
import { loadTaxonomy } from "@/lib/archive";
import siteCopy from "@/lib/site-copy.json";

export const metadata: Metadata = {
  title: `Prints | Studio | ${siteCopy.siteName}`,
  description: "Build strict 2×2, 3×3 and 4×4 grids as one-of-one prints from the live archive: 40×50, 60×75 and 80×100 cm.",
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
          Pick a strict grid: every plate matches on facing, type of bag and bike brand. The grid size sets the print size: 2×2 is 40×50 cm, 3×3 is 60×75 cm, 4×4 is 80×100 cm.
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
