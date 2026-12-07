import type { Metadata } from "next";
import { AmsterdamMapClient } from "@/components/AmsterdamMapClient";
import { loadTaxonomy } from "@/lib/archive";

export const metadata: Metadata = {
  title: "Map | Dry",
  description: "Mostly central Amsterdam, mapped from wherever I walk.",
};

export default function MapPage() {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-6">
      <section className="space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight">
          Amsterdam map
        </h1>
        <p className="max-w-2xl text-sm text-[var(--ink-muted)]">
          Mostly central Amsterdam, mapped from wherever I walk.
        </p>
      </section>

      <AmsterdamMapClient taxonomy={taxonomy} mediaBaseUrl={mediaBaseUrl} />
    </div>
  );
}
