import type { Metadata } from "next";
import { AboutStatsClient } from "@/components/AboutStatsClient";
import { loadTaxonomy } from "@/lib/archive";

export const metadata: Metadata = {
  title: "About | Dry",
  description:
    "Electric bikes in Amsterdam with plastic bags over their saddles.",
};

export default function AboutPage() {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-6">
      <section className="max-w-2xl space-y-4">
        <h1 className="text-2xl font-semibold tracking-tight">About Dry</h1>
        <p className="text-sm leading-relaxed text-[var(--ink-primary)]">
          Electric bikes in Amsterdam, like VanMoofs, cost a small fortune and
          still end up wearing ten-cent supermarket bags to stay dry. Dry
          collects every sighting I photograph across the city.
        </p>
        <p className="text-sm leading-relaxed text-[var(--ink-muted)]">
          Tagging hundreds of saddles by hand made no sense, so I trained a
          small vision model on my Mac instead. I label a small set of bags
          myself. From those examples, the model compares each new saddle
          visually, reads printed store text with OCR, and measures the bag
          color. Every time I correct a guess, it retrains locally and updates
          the site.
        </p>
      </section>

      <AboutStatsClient taxonomy={taxonomy} mediaBaseUrl={mediaBaseUrl} />
    </div>
  );
}
