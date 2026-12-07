import type { Metadata } from "next";
import { ArchiveGridClient } from "@/components/ArchiveGridClient";
import { loadBundle, loadTaxonomy } from "@/lib/archive";

export const metadata: Metadata = {
  title: "Dry | Amsterdam Bicycle Saddle Archive",
  description:
    "Typological archive of plastic-covered bicycle saddles photographed across Amsterdam neighborhoods.",
};

export default function ArchivePage() {
  const bundle = loadBundle();
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-6">
      <section className="space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight">
          Amsterdam Saddle Covers
        </h1>
        <p className="max-w-2xl text-sm text-[var(--ink-muted)]">
          Parked bicycles photographed across Amsterdam with plastic grocery
          bags, mailers, and improvised covers protecting their saddles from rain.
        </p>
      </section>

      <ArchiveGridClient
        specimens={bundle.specimens}
        taxonomy={taxonomy}
        mediaBaseUrl={mediaBaseUrl}
      />
    </div>
  );
}
