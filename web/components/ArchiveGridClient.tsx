"use client";

import { useMemo, useState } from "react";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import { formatNeighborhood, labelFor, mediaUrlFor } from "@/lib/format";
import type { TaxonomyCatalog } from "@/lib/schema";

type SortMode = "slug" | "newest" | "oldest" | "neighborhood";

interface ArchiveGridClientProps {
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
}

export function ArchiveGridClient({
  taxonomy,
  mediaBaseUrl,
}: ArchiveGridClientProps) {
  const { bundle } = useLiveArchive();
  const specimens = bundle.specimens;

  const [neighborhoodFilter, setNeighborhoodFilter] = useState("");
  const [bagOriginFilter, setBagOriginFilter] = useState("");
  const [bagTypeFilter, setBagTypeFilter] = useState("");
  const [bagColorFilter, setBagColorFilter] = useState("");
  const [bikeBrandFilter, setBikeBrandFilter] = useState("");
  const [integrityFilter, setIntegrityFilter] = useState("");
  const [cameraFilter, setCameraFilter] = useState("");
  const [sortMode, setSortMode] = useState<SortMode>("slug");

  const filterOptions = useMemo(() => {
    const collect = (values: Array<string | null | undefined>) =>
      Array.from(
        new Set(
          values.filter((v): v is string => Boolean(v && v.trim().length > 0))
        )
      ).sort((a, b) => a.localeCompare(b));

    return {
      neighborhoods: collect(specimens.map((s) => formatNeighborhood(s))),
      bagOrigins: collect(specimens.map((s) => s.taxonomy.bagOrigin)),
      bagTypes: collect(specimens.map((s) => s.taxonomy.bagType)),
      bagColors: collect(specimens.map((s) => s.taxonomy.bagColor)),
      bikeBrands: collect(specimens.map((s) => s.taxonomy.bikeBrand)),
      integrities: collect(specimens.map((s) => s.taxonomy.integrity)),
      cameras: collect(specimens.map((s) => s.camera.profile)),
    };
  }, [specimens]);

  const filtered = useMemo(() => {
    const matching = specimens.filter((s) => {
      if (neighborhoodFilter && formatNeighborhood(s) !== neighborhoodFilter) {
        return false;
      }
      if (bagOriginFilter && s.taxonomy.bagOrigin !== bagOriginFilter) {
        return false;
      }
      if (bagTypeFilter && s.taxonomy.bagType !== bagTypeFilter) {
        return false;
      }
      if (bagColorFilter && s.taxonomy.bagColor !== bagColorFilter) {
        return false;
      }
      if (bikeBrandFilter && s.taxonomy.bikeBrand !== bikeBrandFilter) {
        return false;
      }
      if (integrityFilter && s.taxonomy.integrity !== integrityFilter) {
        return false;
      }
      if (cameraFilter && s.camera.profile !== cameraFilter) {
        return false;
      }
      return true;
    });

    return [...matching].sort((a, b) => {
      if (sortMode === "newest") {
        return b.capturedAt.localeCompare(a.capturedAt);
      }
      if (sortMode === "oldest") {
        return a.capturedAt.localeCompare(b.capturedAt);
      }
      if (sortMode === "neighborhood") {
        return formatNeighborhood(a).localeCompare(formatNeighborhood(b));
      }
      return a.slug.localeCompare(b.slug);
    });
  }, [
    specimens,
    neighborhoodFilter,
    bagOriginFilter,
    bagTypeFilter,
    bagColorFilter,
    bikeBrandFilter,
    integrityFilter,
    cameraFilter,
    sortMode,
  ]);

  const hasActiveFilters = Boolean(
    neighborhoodFilter ||
      bagOriginFilter ||
      bagTypeFilter ||
      bagColorFilter ||
      bikeBrandFilter ||
      integrityFilter ||
      cameraFilter
  );

  function resetFilters() {
    setNeighborhoodFilter("");
    setBagOriginFilter("");
    setBagTypeFilter("");
    setBagColorFilter("");
    setBikeBrandFilter("");
    setIntegrityFilter("");
    setCameraFilter("");
  }

  if (specimens.length === 0) {
    return (
      <section className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-10 text-center">
        <p className="text-sm text-[var(--ink-muted)]">
          No curated plates yet. Mark sightings as Curated in Dry to publish
          them here.
        </p>
      </section>
    );
  }

  return (
    <section aria-label="Specimen catalog" className="space-y-6">
      <div className="flex flex-wrap items-center gap-2 border-y border-[var(--line-hairline)] py-3 text-xs">
        <select
          aria-label="Filter by neighborhood"
          value={neighborhoodFilter}
          onChange={(e) => setNeighborhoodFilter(e.target.value)}
          className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1.5"
        >
          <option value="">All neighborhoods</option>
          {filterOptions.neighborhoods.map((name) => (
            <option key={name} value={name}>
              {name}
            </option>
          ))}
        </select>

        <select
          aria-label="Filter by bag origin"
          value={bagOriginFilter}
          onChange={(e) => setBagOriginFilter(e.target.value)}
          className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1.5"
        >
          <option value="">All bag origins</option>
          {filterOptions.bagOrigins.map((id) => (
            <option key={id} value={id}>
              {labelFor(id, taxonomy.bagOrigin)}
            </option>
          ))}
        </select>

        <select
          aria-label="Filter by bag type"
          value={bagTypeFilter}
          onChange={(e) => setBagTypeFilter(e.target.value)}
          className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1.5"
        >
          <option value="">All bag types</option>
          {filterOptions.bagTypes.map((id) => (
            <option key={id} value={id}>
              {labelFor(id, taxonomy.bagType)}
            </option>
          ))}
        </select>

        <select
          aria-label="Filter by bag color"
          value={bagColorFilter}
          onChange={(e) => setBagColorFilter(e.target.value)}
          className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1.5"
        >
          <option value="">All colors</option>
          {filterOptions.bagColors.map((id) => (
            <option key={id} value={id}>
              {labelFor(id, taxonomy.bagColor)}
            </option>
          ))}
        </select>

        <select
          aria-label="Filter by bike brand"
          value={bikeBrandFilter}
          onChange={(e) => setBikeBrandFilter(e.target.value)}
          className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1.5"
        >
          <option value="">All brands</option>
          {filterOptions.bikeBrands.map((id) => (
            <option key={id} value={id}>
              {labelFor(id, taxonomy.bikeBrand)}
            </option>
          ))}
        </select>

        <select
          aria-label="Filter by integrity"
          value={integrityFilter}
          onChange={(e) => setIntegrityFilter(e.target.value)}
          className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1.5"
        >
          <option value="">All conditions</option>
          {filterOptions.integrities.map((id) => (
            <option key={id} value={id}>
              {labelFor(id, taxonomy.integrity)}
            </option>
          ))}
        </select>

        <select
          aria-label="Filter by camera profile"
          value={cameraFilter}
          onChange={(e) => setCameraFilter(e.target.value)}
          className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1.5"
        >
          <option value="">All cameras</option>
          {filterOptions.cameras.map((id) => (
            <option key={id} value={id}>
              {labelFor(id, taxonomy.cameraProfile)}
            </option>
          ))}
        </select>

        <select
          aria-label="Sort specimens"
          value={sortMode}
          onChange={(e) => setSortMode(e.target.value as SortMode)}
          className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1.5"
        >
          <option value="slug">Sort: Catalog</option>
          <option value="newest">Sort: Newest</option>
          <option value="oldest">Sort: Oldest</option>
          <option value="neighborhood">Sort: Neighborhood</option>
        </select>

        <div className="ml-auto flex items-center gap-3">
          <span className="mono-meta text-[var(--ink-muted)]">
            {filtered.length} / {specimens.length}
          </span>
          {hasActiveFilters && (
            <button
              type="button"
              onClick={resetFilters}
              className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1 hover:border-[var(--ink-primary)]"
            >
              Reset
            </button>
          )}
        </div>
      </div>

      {filtered.length === 0 ? (
        <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-8 text-center text-sm text-[var(--ink-muted)]">
          No specimens match the selected filters.
        </div>
      ) : (
        <div className="grid grid-cols-2 gap-x-5 gap-y-8 sm:grid-cols-3 md:grid-cols-4">
          {filtered.map((specimen) => {
            const img800 = mediaUrlFor(specimen.images.w800, mediaBaseUrl);
            const img1600 = mediaUrlFor(specimen.images.w1600, mediaBaseUrl);
            const origin = labelFor(
              specimen.taxonomy.bagOrigin,
              taxonomy.bagOrigin
            );
            const brand = labelFor(
              specimen.taxonomy.bikeBrand,
              taxonomy.bikeBrand
            );

            return (
              <a
                key={specimen.id}
                href={`/specimen/${specimen.slug}`}
                className="group block"
              >
                <figure className="space-y-2.5">
                  <div className="aspect-[4/5] w-full overflow-hidden rounded-sm border border-[var(--line-hairline)] bg-[var(--bg-surface)]">
                    <img
                      src={img800}
                      srcSet={`${img800} 800w, ${img1600} 1600w`}
                      sizes="(max-width: 640px) 46vw, (max-width: 1024px) 30vw, 260px"
                      alt={`${specimen.slug}: ${origin} bag on ${brand} bicycle in ${formatNeighborhood(specimen)}`}
                      loading="lazy"
                      className="h-full w-full object-cover transition-transform duration-300 group-hover:scale-[1.02]"
                    />
                  </div>
                  <figcaption className="space-y-0.5 text-xs">
                    <div className="flex items-center justify-between gap-2">
                      <span className="mono-meta font-medium text-[var(--ink-primary)]">
                        {specimen.slug}
                      </span>
                      <span className="mono-meta text-[11px] text-[var(--ink-muted)]">
                        {specimen.capturedAt.slice(0, 10)}
                      </span>
                    </div>
                    <p className="truncate text-[var(--ink-muted)]">
                      {formatNeighborhood(specimen)}
                    </p>
                    <p className="truncate text-[var(--ink-primary)]">
                      {origin} / {brand}
                    </p>
                  </figcaption>
                </figure>
              </a>
            );
          })}
        </div>
      )}
    </section>
  );
}
