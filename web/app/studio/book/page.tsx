import type { Metadata } from "next";
import { StudioBookClient } from "@/components/StudioBookClient";
import { StudioNav } from "@/components/StudioNav";
import { loadTaxonomy } from "@/lib/archive";
import siteCopy from "@/lib/site-copy.json";

export const metadata: Metadata = {
  title: `Book | Studio | ${siteCopy.siteName}`,
  description: "Auto-sequenced book dummy preview and print export.",
  robots: { index: false, follow: false },
};

export default function StudioBookPage() {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-6">
      <StudioNav active="book" />
      <section className="no-print space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight sm:text-3xl">
          Book
        </h1>
        <p className="max-w-2xl text-sm leading-relaxed text-[var(--ink-muted)]">
          Auto-sequenced directly from the live archive. Inspect spreads below or export the layout for InDesign.
        </p>
      </section>
      <StudioBookClient taxonomy={taxonomy} mediaBaseUrl={mediaBaseUrl} />
    </div>
  );
}
