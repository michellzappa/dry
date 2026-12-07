import type { Metadata } from "next";
import {
  AmsterdamMapClient,
  type ProjectedMapSpecimen,
} from "@/components/AmsterdamMapClient";
import { loadAmsterdamMapProjection, projectCoordinate } from "@/lib/amsterdam-map";
import {
  formatNeighborhood,
  labelFor,
  loadBundle,
  loadTaxonomy,
  mediaUrlFor,
} from "@/lib/archive";

export const metadata: Metadata = {
  title: "Map | Dry",
  description:
    "Distribution of cataloged bicycle saddle covers across Amsterdam neighborhoods.",
};

export default function MapPage() {
  const bundle = loadBundle();
  const taxonomy = loadTaxonomy();
  const projection = loadAmsterdamMapProjection();

  const projectedSpecimens: ProjectedMapSpecimen[] = bundle.specimens.map(
    (s) => {
      const hasCoords =
        typeof s.location.latitude === "number" &&
        typeof s.location.longitude === "number";
      const point = hasCoords
        ? projectCoordinate(
            s.location.latitude as number,
            s.location.longitude as number,
            projection.bounds
          )
        : null;

      return {
        slug: s.slug,
        x: point ? point.x : null,
        y: point ? point.y : null,
        buurtCode: s.location.buurtCode,
        neighborhoodLabel: formatNeighborhood(s),
        bagOriginLabel: labelFor(s.taxonomy.bagOrigin, taxonomy.bagOrigin),
        bikeBrandLabel: labelFor(s.taxonomy.bikeBrand, taxonomy.bikeBrand),
        capturedDate: s.capturedAt.slice(0, 10),
        thumbUrl: mediaUrlFor(s.images.w800),
      };
    }
  );

  return (
    <div className="space-y-6">
      <section className="space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight">
          Neighborhood Map
        </h1>
        <p className="max-w-2xl text-sm text-[var(--ink-muted)]">
          All 518 Amsterdam administrative neighborhoods shaded by exported
          sighting count. Point markers use {bundle.gpsPolicy} coordinates.
        </p>
      </section>

      <AmsterdamMapClient
        width={projection.width}
        height={projection.height}
        features={projection.features}
        specimens={projectedSpecimens}
      />
    </div>
  );
}
