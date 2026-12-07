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

  return (
    <div className="space-y-6">
      <section className="max-w-2xl space-y-4">
        <h1 className="text-2xl font-semibold tracking-tight">About Dry</h1>
        <p className="text-sm leading-relaxed text-[var(--ink-primary)]">
          Dry collects photos of electric bikes in Amsterdam, like VanMoofs, with
          plastic bags over their saddles.
        </p>
      </section>

      <AboutStatsClient taxonomy={taxonomy} />
    </div>
  );
}
