import type { Metadata } from "next";
import { AmsterdamMapClient } from "@/components/AmsterdamMapClient";
import { loadAmsterdamMapProjection } from "@/lib/amsterdam-map";
import { loadTaxonomy } from "@/lib/archive";

export const metadata: Metadata = {
  title: "Map | Dry",
  description:
    "Distribution of cataloged bicycle saddle covers across Amsterdam neighborhoods.",
};

export default function MapPage() {
  const taxonomy = loadTaxonomy();
  const projection = loadAmsterdamMapProjection();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-6">
      <section className="space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight">
          Neighborhood Map
        </h1>
        <p className="max-w-2xl text-sm text-[var(--ink-muted)]">
          Amsterdam administrative neighborhoods shaded by sighting count. Point
          markers use coarsened public coordinates.
        </p>
      </section>

      <AmsterdamMapClient
        width={projection.width}
        height={projection.height}
        bounds={projection.bounds}
        features={projection.features}
        taxonomy={taxonomy}
        mediaBaseUrl={mediaBaseUrl}
      />
    </div>
  );
}
