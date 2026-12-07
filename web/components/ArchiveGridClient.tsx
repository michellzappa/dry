"use client";

import { useEffect, useMemo, useState } from "react";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import {
  formatNeighborhood,
  formatSpecimenAlt,
  formatTaxonomySummary,
  labelFor,
  mediaUrlFor,
  publicSpecimenKey,
} from "@/lib/format";
import type { TaxonomyCatalog } from "@/lib/schema";

const PAGE_SIZE = 60;

type SortMode = "newest" | "oldest" | "neighborhood";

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
  const [sortMode, setSortMode] = useState<SortMode>("newest");
  const [visibleCount, setVisibleCount] = useState(PAGE_SIZE);
  const [filtersHydrated, setFiltersHydrated] = useState(false);

  useEffect(() => {
    const params = new URLSearchParams(window.location.search);
    const n = params.get("neighborhood") || "";
    const o = params.get("origin") || "";
    const t = params.get("type") || "";
    const c = params.get("color") || "";
    const b = params.get("brand") || "";
    const i = params.get("integrity") || "";
    const cam = params.get("camera") || "";
    const s = params.get("sort") || "";

    if (n) setNeighborhoodFilter(n);
    if (o) setBagOriginFilter(o);
    if (t) setBagTypeFilter(t);
    if (c) setBagColorFilter(c);
    if (b) setBikeBrandFilter(b);
    if (i) setIntegrityFilter(i);
    if (cam) setCameraFilter(cam);
    if (s === "newest" || s === "oldest" || s === "neighborhood") {
      setSortMode(s);
    }
    setFiltersHydrated(true);
  }, []);

  useEffect(() => {
    if (!filtersHydrated) return;
    const params = new URLSearchParams();
    if (neighborhoodFilter) params.set("neighborhood", neighborhoodFilter);
    if (bagOriginFilter) params.set("origin", bagOriginFilter);
    if (bagTypeFilter) params.set("type", bagTypeFilter);
    if (bagColorFilter) params.set("color", bagColorFilter);
    if (bikeBrandFilter) params.set("brand", bikeBrandFilter);
    if (integrityFilter) params.set("integrity", integrityFilter);
    if (cameraFilter) params.set("camera", cameraFilter);
    if (sortMode !== "newest") params.set("sort", sortMode);

    const qs = params.toString();
    const nextUrl = qs ? `${window.location.pathname}?${qs}` : window.location.pathname;
    const currentUrl = `${window.location.pathname}${window.location.search}`;
    if (nextUrl !== currentUrl) {
      window.history.replaceState(null, "", nextUrl);
    }
  }, [
    filtersHydrated,
    neighborhoodFilter,
    bagOriginFilter,
    bagTypeFilter,
    bagColorFilter,
    bikeBrandFilter,
    integrityFilter,
    cameraFilter,
    sortMode,
  ]);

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
      if (sortMode === "oldest") {
        const byDate = a.capturedAt.localeCompare(b.capturedAt);
        return byDate !== 0 ? byDate : a.id.localeCompare(b.id);
      }
      if (sortMode === "neighborhood") {
        const byPlace = formatNeighborhood(a).localeCompare(
          formatNeighborhood(b)
        );
        if (byPlace !== 0) return byPlace;
      }
      const byDateDesc = b.capturedAt.localeCompare(a.capturedAt);
      return byDateDesc !== 0 ? byDateDesc : a.id.localeCompare(b.id);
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
    setVisibleCount(PAGE_SIZE);
  }

  const displayed = useMemo(
    () => filtered.slice(0, visibleCount),
    [filtered, visibleCount]
  );

  if (specimens.length === 0) {
    return (
      <section className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-10 text-center">
        <p className="text-sm text-[var(--ink-muted)]">
          No plates published yet.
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
          onChange={(e) => {
            setNeighborhoodFilter(e.target.value);
            setVisibleCount(PAGE_SIZE);
          }}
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
          onChange={(e) => {
            setBagOriginFilter(e.target.value);
            setVisibleCount(PAGE_SIZE);
          }}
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
          onChange={(e) => {
            setBagTypeFilter(e.target.value);
            setVisibleCount(PAGE_SIZE);
          }}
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
          onChange={(e) => {
            setBagColorFilter(e.target.value);
            setVisibleCount(PAGE_SIZE);
          }}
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
          onChange={(e) => {
            setBikeBrandFilter(e.target.value);
            setVisibleCount(PAGE_SIZE);
          }}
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
          onChange={(e) => {
            setIntegrityFilter(e.target.value);
            setVisibleCount(PAGE_SIZE);
          }}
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
          onChange={(e) => {
            setCameraFilter(e.target.value);
            setVisibleCount(PAGE_SIZE);
          }}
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
          onChange={(e) => {
            setSortMode(e.target.value as SortMode);
            setVisibleCount(PAGE_SIZE);
          }}
          className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1.5"
        >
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
        <div className="space-y-6">
          <div className="grid grid-cols-2 gap-x-5 gap-y-8 sm:grid-cols-3 md:grid-cols-4">
            {displayed.map((specimen) => {
              const img800 = mediaUrlFor(specimen.images.w800, mediaBaseUrl);
              const img1600 = mediaUrlFor(specimen.images.w1600, mediaBaseUrl);
              const publicKey = publicSpecimenKey(specimen);
              const taxonomySummary = formatTaxonomySummary(specimen, taxonomy);
              const rawHex = specimen.ml?.dominantColorHex;
              const validColorHex =
                rawHex && /^#[0-9a-fA-F]{6}$/.test(rawHex) ? rawHex : null;
              const fallbackColorLabel = specimen.taxonomy.bagColor
                ? labelFor(specimen.taxonomy.bagColor, taxonomy.bagColor)
                : null;
              const secondaryLabel = taxonomySummary || fallbackColorLabel;

              return (
                <a
                  key={specimen.id}
                  href={`/specimen/${publicKey}`}
                  className="group block"
                >
                  <figure className="space-y-2.5">
                    <div className="aspect-[4/5] w-full overflow-hidden rounded-sm border border-[var(--line-hairline)] bg-[var(--bg-surface)]">
                      <img
                        src={img800}
                        srcSet={`${img800} 800w, ${img1600} 1600w`}
                        sizes="(max-width: 640px) 46vw, (max-width: 1024px) 30vw, 260px"
                        alt={formatSpecimenAlt(specimen, taxonomy)}
                        loading="lazy"
                        className="h-full w-full object-cover transition-transform duration-300 group-hover:scale-[1.02]"
                      />
                    </div>
                    <figcaption className="space-y-0.5 text-xs">
                      <div className="flex items-baseline justify-between gap-2">
                        <span className="truncate font-medium text-[var(--ink-primary)]">
                          {formatNeighborhood(specimen)}
                        </span>
                        <span className="mono-meta shrink-0 text-[11px] text-[var(--ink-muted)]">
                          {specimen.capturedAt.slice(0, 10)}
                        </span>
                      </div>
                      {(validColorHex !== null || secondaryLabel !== null) && (
                        <p className="flex items-center gap-1.5 truncate text-[var(--ink-muted)]">
                          {validColorHex !== null && (
                            <span
                              aria-hidden="true"
                              className="inline-block h-[7px] w-[7px] shrink-0 rounded-full border border-[var(--line-hairline)]"
                              style={{ backgroundColor: validColorHex }}
                            />
                          )}
                          {secondaryLabel !== null && (
                            <span className="truncate">{secondaryLabel}</span>
                          )}
                        </p>
                      )}
                    </figcaption>
                  </figure>
                </a>
              );
            })}
          </div>

          {filtered.length > visibleCount && (
            <div className="flex flex-wrap items-center justify-center gap-3 pt-2 text-xs">
              <span className="mono-meta text-[var(--ink-muted)]">
                Showing {displayed.length} of {filtered.length}
              </span>
              <button
                type="button"
                onClick={() => setVisibleCount((prev) => prev + PAGE_SIZE)}
                className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-3 py-1.5 hover:border-[var(--ink-primary)]"
              >
                Load more (+{Math.min(PAGE_SIZE, filtered.length - visibleCount)})
              </button>
              <button
                type="button"
                onClick={() => setVisibleCount(filtered.length)}
                className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-3 py-1.5 text-[var(--ink-muted)] hover:border-[var(--ink-primary)] hover:text-[var(--ink-primary)]"
              >
                Show all
              </button>
            </div>
          )}
        </div>
      )}
    </section>
  );
}
