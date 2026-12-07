import type { Metadata } from "next";
import { AboutStatsClient } from "@/components/AboutStatsClient";
import { loadTaxonomy } from "@/lib/archive";

export const metadata: Metadata = {
  title: "About | Dry",
  description:
    "Methodology, coordinate privacy policy, and catalog counts for the Dry archive.",
};

export default function AboutPage() {
  const taxonomy = loadTaxonomy();

  return (
    <div className="space-y-6">
      <section className="max-w-2xl space-y-4">
        <h1 className="text-2xl font-semibold tracking-tight">About Dry</h1>
        <p className="text-sm leading-relaxed text-[var(--ink-primary)]">
          Dry catalogs parked bicycles in Amsterdam that have plastic bags,
          mailers, or improvised covers tied over their saddles.
        </p>
        <p className="text-sm leading-relaxed text-[var(--ink-muted)]">
          Each entry groups burst photographs from a single sighting into one
          cropped plate. Neighborhood boundaries come from Gemeente Amsterdam
          administrative polygons rather than generic geocoding.
        </p>
      </section>

      <AboutStatsClient taxonomy={taxonomy} />
    </div>
  );
}
