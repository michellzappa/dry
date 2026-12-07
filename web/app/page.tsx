import type { Metadata } from "next";
import { ArchiveGridClient } from "@/components/ArchiveGridClient";
import { loadTaxonomy } from "@/lib/archive";

export const metadata: Metadata = {
  title: "Dry | Amsterdam electric bike saddles",
  description:
    "Electric bikes in Amsterdam, like VanMoofs, with plastic bags over their saddles.",
};

export default function ArchivePage() {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-6">
      <section className="space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight">
          Electric bikes in Amsterdam
        </h1>
        <p className="max-w-2xl text-sm text-[var(--ink-muted)]">
          Electric bikes like VanMoofs parked around Amsterdam with plastic bags
          pulled over their saddles.
        </p>
      </section>

      <ArchiveGridClient taxonomy={taxonomy} mediaBaseUrl={mediaBaseUrl} />
    </div>
  );
}
