"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import {
  BIKE_STATE_FALLBACK_OPTIONS,
  SADDLE_FACING_FALLBACK_OPTIONS,
  TIME_OF_DAY_OPTIONS,
  formatNeighborhood,
  formatSpecimenAlt,
  formatTaxonomySummary,
  labelFor,
  mediaUrlFor,
  publicSpecimenKey,
  timeOfDayFor,
} from "@/lib/format";
import type { BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";

const PAGE_SIZE = 24;

type SortMode = "newest" | "oldest" | "neighborhood";

type FilterAxis =
  | "neighborhood"
  | "origin"
  | "type"
  | "color"
  | "brand"
  | "integrity"
  | "state"
  | "facing"
  | "time"
  | "camera";

interface FacetOption {
  value: string;
  label: string;
  count: number;
}

interface FacetGroup {
  total: number;
  options: FacetOption[];
}

function ProgressivePlateImage({
  src,
  alt,
  eager,
  placeholderHex,
}: {
  src: string;
  alt: string;
  eager: boolean;
  placeholderHex: string | null;
}) {
  const imgRef = useRef<HTMLImageElement | null>(null);
  const [loaded, setLoaded] = useState(false);

  useEffect(() => {
    const img = imgRef.current;
    setLoaded(Boolean(img && img.complete && img.naturalWidth > 0));
  }, [src]);

  return (
    <div className="relative aspect-[4/5] w-full overflow-hidden rounded-sm border border-[var(--line-hairline)] bg-[var(--bg-surface)]">
      {placeholderHex && !loaded && (
        <span
          aria-hidden="true"
          className="pointer-events-none absolute inset-0 opacity-15"
          style={{ backgroundColor: placeholderHex }}
        />
      )}
      <img
        ref={imgRef}
        src={src}
        alt={alt}
        loading={eager ? "eager" : "lazy"}
        decoding="async"
        fetchPriority={eager ? "high" : "low"}
        onLoad={() => setLoaded(true)}
        onError={() => setLoaded(true)}
        className={`relative h-full w-full object-cover transition-[opacity,transform] duration-300 group-hover:scale-[1.02] ${
          loaded ? "opacity-100" : "opacity-0"
        }`}
      />
    </div>
  );
}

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
  const [bikeStateFilter, setBikeStateFilter] = useState("");
  const [saddleFacingFilter, setSaddleFacingFilter] = useState("");
  const [timeFilter, setTimeFilter] = useState("");
  const [cameraFilter, setCameraFilter] = useState("");
  const [sortMode, setSortMode] = useState<SortMode>("newest");
  const [visibleCount, setVisibleCount] = useState(PAGE_SIZE);
  const [filtersHydrated, setFiltersHydrated] = useState(false);
  const loadMoreSentinelRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    const params = new URLSearchParams(window.location.search);
    const n = params.get("neighborhood") || "";
    const o = params.get("origin") || "";
    const t = params.get("type") || "";
    const c = params.get("color") || "";
    const b = params.get("brand") || "";
    const i = params.get("integrity") || "";
    const st = params.get("state") || "";
    const fac = params.get("facing") || "";
    const tm = params.get("time") || "";
    const cam = params.get("camera") || "";
    const s = params.get("sort") || "";

    if (n) setNeighborhoodFilter(n);
    if (o) setBagOriginFilter(o);
    if (t) setBagTypeFilter(t);
    if (c) setBagColorFilter(c);
    if (b) setBikeBrandFilter(b);
    if (i) setIntegrityFilter(i);
    if (st) setBikeStateFilter(st);
    if (fac) setSaddleFacingFilter(fac);
    if (tm) setTimeFilter(tm);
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
    if (bikeStateFilter) params.set("state", bikeStateFilter);
    if (saddleFacingFilter) params.set("facing", saddleFacingFilter);
    if (timeFilter) params.set("time", timeFilter);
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
    bikeStateFilter,
    saddleFacingFilter,
    timeFilter,
    cameraFilter,
    sortMode,
  ]);

  const matchesSpecimen = useCallback(
    (s: BundleSpecimen, excluding?: FilterAxis): boolean => {
      if (
        excluding !== "neighborhood" &&
        neighborhoodFilter &&
        formatNeighborhood(s) !== neighborhoodFilter
      ) {
        return false;
      }
      if (
        excluding !== "origin" &&
        bagOriginFilter &&
        s.taxonomy.bagOrigin?.trim() !== bagOriginFilter
      ) {
        return false;
      }
      if (
        excluding !== "type" &&
        bagTypeFilter &&
        s.taxonomy.bagType?.trim() !== bagTypeFilter
      ) {
        return false;
      }
      if (
        excluding !== "color" &&
        bagColorFilter &&
        s.taxonomy.bagColor?.trim() !== bagColorFilter
      ) {
        return false;
      }
      if (
        excluding !== "brand" &&
        bikeBrandFilter &&
        s.taxonomy.bikeBrand?.trim() !== bikeBrandFilter
      ) {
        return false;
      }
      if (
        excluding !== "integrity" &&
        integrityFilter &&
        s.taxonomy.integrity?.trim() !== integrityFilter
      ) {
        return false;
      }
      if (
        excluding !== "state" &&
        bikeStateFilter &&
        s.taxonomy.bikeState?.trim() !== bikeStateFilter
      ) {
        return false;
      }
      if (
        excluding !== "facing" &&
        saddleFacingFilter &&
        s.taxonomy.saddleFacing?.trim() !== saddleFacingFilter
      ) {
        return false;
      }
      if (
        excluding !== "time" &&
        timeFilter &&
        timeOfDayFor(s.capturedAt) !== timeFilter
      ) {
        return false;
      }
      if (
        excluding !== "camera" &&
        cameraFilter &&
        s.camera.profile?.trim() !== cameraFilter
      ) {
        return false;
      }
      return true;
    },
    [
      neighborhoodFilter,
      bagOriginFilter,
      bagTypeFilter,
      bagColorFilter,
      bikeBrandFilter,
      integrityFilter,
      bikeStateFilter,
      saddleFacingFilter,
      timeFilter,
      cameraFilter,
    ]
  );

  const hasAny = useMemo(
    () => ({
      bagTypes: specimens.some((s) => Boolean(s.taxonomy.bagType?.trim())),
      integrities: specimens.some((s) => Boolean(s.taxonomy.integrity?.trim())),
      bikeStates: specimens.some((s) => Boolean(s.taxonomy.bikeState?.trim())),
      saddleFacings: specimens.some((s) => Boolean(s.taxonomy.saddleFacing?.trim())),
    }),
    [specimens]
  );

  const filterFacets = useMemo(() => {
    const buildFacet = (
      axis: FilterAxis,
      extractValue: (s: BundleSpecimen) => string | null | undefined,
      currentValue: string,
      labelLookup?: (id: string) => string
    ): FacetGroup => {
      const pool = specimens.filter((s) => matchesSpecimen(s, axis));
      const counts = new Map<string, number>();
      for (const s of pool) {
        const val = extractValue(s)?.trim();
        if (!val) continue;
        counts.set(val, (counts.get(val) || 0) + 1);
      }
      if (currentValue && !counts.has(currentValue)) {
        counts.set(currentValue, 0);
      }
      const options = Array.from(counts.entries())
        .map(([value, count]) => ({
          value,
          label: labelLookup ? labelLookup(value) : value,
          count,
        }))
        .sort((a, b) =>
          b.count !== a.count ? b.count - a.count : a.label.localeCompare(b.label)
        );
      return { total: pool.length, options };
    };

    const bikeStateOptions =
      taxonomy.bikeState && taxonomy.bikeState.length > 0
        ? taxonomy.bikeState
        : BIKE_STATE_FALLBACK_OPTIONS;
    const saddleFacingOptions =
      taxonomy.saddleFacing && taxonomy.saddleFacing.length > 0
        ? taxonomy.saddleFacing
        : SADDLE_FACING_FALLBACK_OPTIONS;

    return {
      neighborhoods: buildFacet(
        "neighborhood",
        (s) => formatNeighborhood(s),
        neighborhoodFilter
      ),
      bagOrigins: buildFacet(
        "origin",
        (s) => s.taxonomy.bagOrigin,
        bagOriginFilter,
        (id) => labelFor(id, taxonomy.bagOrigin)
      ),
      bagTypes: buildFacet(
        "type",
        (s) => s.taxonomy.bagType,
        bagTypeFilter,
        (id) => labelFor(id, taxonomy.bagType)
      ),
      bagColors: buildFacet(
        "color",
        (s) => s.taxonomy.bagColor,
        bagColorFilter,
        (id) => labelFor(id, taxonomy.bagColor)
      ),
      bikeBrands: buildFacet(
        "brand",
        (s) => s.taxonomy.bikeBrand,
        bikeBrandFilter,
        (id) => labelFor(id, taxonomy.bikeBrand)
      ),
      integrities: buildFacet(
        "integrity",
        (s) => s.taxonomy.integrity,
        integrityFilter,
        (id) => labelFor(id, taxonomy.integrity)
      ),
      bikeStates: buildFacet(
        "state",
        (s) => s.taxonomy.bikeState,
        bikeStateFilter,
        (id) => labelFor(id, bikeStateOptions)
      ),
      saddleFacings: buildFacet(
        "facing",
        (s) => s.taxonomy.saddleFacing,
        saddleFacingFilter,
        (id) => labelFor(id, saddleFacingOptions)
      ),
      timeOfDay: buildFacet(
        "time",
        (s) => timeOfDayFor(s.capturedAt),
        timeFilter,
        (id) => labelFor(id, TIME_OF_DAY_OPTIONS)
      ),
      cameras: buildFacet(
        "camera",
        (s) => s.camera.profile,
        cameraFilter,
        (id) => labelFor(id, taxonomy.cameraProfile)
      ),
    };
  }, [
    specimens,
    taxonomy,
    matchesSpecimen,
    neighborhoodFilter,
    bagOriginFilter,
    bagTypeFilter,
    bagColorFilter,
    bikeBrandFilter,
    integrityFilter,
    bikeStateFilter,
    saddleFacingFilter,
    timeFilter,
    cameraFilter,
  ]);

  const filtered = useMemo(() => {
    const matching = specimens.filter((s) => matchesSpecimen(s));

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
  }, [specimens, matchesSpecimen, sortMode]);

  const hasActiveFilters = Boolean(
    neighborhoodFilter ||
      bagOriginFilter ||
      bagTypeFilter ||
      bagColorFilter ||
      bikeBrandFilter ||
      integrityFilter ||
      bikeStateFilter ||
      saddleFacingFilter ||
      timeFilter ||
      cameraFilter
  );

  function resetFilters() {
    setNeighborhoodFilter("");
    setBagOriginFilter("");
    setBagTypeFilter("");
    setBagColorFilter("");
    setBikeBrandFilter("");
    setIntegrityFilter("");
    setBikeStateFilter("");
    setSaddleFacingFilter("");
    setTimeFilter("");
    setCameraFilter("");
    setVisibleCount(PAGE_SIZE);
  }

  const displayed = useMemo(
    () => filtered.slice(0, visibleCount),
    [filtered, visibleCount]
  );

  useEffect(() => {
    const sentinel = loadMoreSentinelRef.current;
    if (!sentinel || filtered.length <= visibleCount) return;

    const observer = new IntersectionObserver(
      (entries) => {
        if (entries.some((entry) => entry.isIntersecting)) {
          setVisibleCount((prev) => Math.min(prev + PAGE_SIZE, filtered.length));
        }
      },
      { rootMargin: "400px 0px" }
    );
    observer.observe(sentinel);
    return () => observer.disconnect();
  }, [filtered.length, visibleCount]);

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
          <option value="">
            All neighborhoods ({filterFacets.neighborhoods.total})
          </option>
          {filterFacets.neighborhoods.options.map((item) => (
            <option key={item.value} value={item.value}>
              {item.label} ({item.count})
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
          <option value="">
            All bag origins ({filterFacets.bagOrigins.total})
          </option>
          {filterFacets.bagOrigins.options.map((item) => (
            <option key={item.value} value={item.value}>
              {item.label} ({item.count})
            </option>
          ))}
        </select>

        {(hasAny.bagTypes || Boolean(bagTypeFilter)) && (
          <select
            aria-label="Filter by bag type"
            value={bagTypeFilter}
            onChange={(e) => {
              setBagTypeFilter(e.target.value);
              setVisibleCount(PAGE_SIZE);
            }}
            className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1.5"
          >
            <option value="">
              All bag types ({filterFacets.bagTypes.total})
            </option>
            {filterFacets.bagTypes.options.map((item) => (
              <option key={item.value} value={item.value}>
                {item.label} ({item.count})
              </option>
            ))}
          </select>
        )}

        <select
          aria-label="Filter by bag color"
          value={bagColorFilter}
          onChange={(e) => {
            setBagColorFilter(e.target.value);
            setVisibleCount(PAGE_SIZE);
          }}
          className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1.5"
        >
          <option value="">All colors ({filterFacets.bagColors.total})</option>
          {filterFacets.bagColors.options.map((item) => (
            <option key={item.value} value={item.value}>
              {item.label} ({item.count})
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
          <option value="">
            All brands ({filterFacets.bikeBrands.total})
          </option>
          {filterFacets.bikeBrands.options.map((item) => (
            <option key={item.value} value={item.value}>
              {item.label} ({item.count})
            </option>
          ))}
        </select>

        {(hasAny.integrities || Boolean(integrityFilter)) && (
          <select
            aria-label="Filter by integrity"
            value={integrityFilter}
            onChange={(e) => {
              setIntegrityFilter(e.target.value);
              setVisibleCount(PAGE_SIZE);
            }}
            className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1.5"
          >
            <option value="">
              All conditions ({filterFacets.integrities.total})
            </option>
            {filterFacets.integrities.options.map((item) => (
              <option key={item.value} value={item.value}>
                {item.label} ({item.count})
              </option>
            ))}
          </select>
        )}

        <select
          aria-label="Filter by time of day"
          value={timeFilter}
          onChange={(e) => {
            setTimeFilter(e.target.value);
            setVisibleCount(PAGE_SIZE);
          }}
          className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1.5"
        >
          <option value="">All times ({filterFacets.timeOfDay.total})</option>
          {filterFacets.timeOfDay.options.map((item) => (
            <option key={item.value} value={item.value}>
              {item.label} ({item.count})
            </option>
          ))}
        </select>

        {(hasAny.bikeStates || Boolean(bikeStateFilter)) && (
          <select
            aria-label="Filter by bike state"
            value={bikeStateFilter}
            onChange={(e) => {
              setBikeStateFilter(e.target.value);
              setVisibleCount(PAGE_SIZE);
            }}
            className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1.5"
          >
            <option value="">
              All states ({filterFacets.bikeStates.total})
            </option>
            {filterFacets.bikeStates.options.map((item) => (
              <option key={item.value} value={item.value}>
                {item.label} ({item.count})
              </option>
            ))}
          </select>
        )}

        {(hasAny.saddleFacings || Boolean(saddleFacingFilter)) && (
          <select
            aria-label="Filter by saddle facing"
            value={saddleFacingFilter}
            onChange={(e) => {
              setSaddleFacingFilter(e.target.value);
              setVisibleCount(PAGE_SIZE);
            }}
            className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1.5"
          >
            <option value="">
              All facings ({filterFacets.saddleFacings.total})
            </option>
            {filterFacets.saddleFacings.options.map((item) => (
              <option key={item.value} value={item.value}>
                {item.label} ({item.count})
              </option>
            ))}
          </select>
        )}

        <select
          aria-label="Filter by camera profile"
          value={cameraFilter}
          onChange={(e) => {
            setCameraFilter(e.target.value);
            setVisibleCount(PAGE_SIZE);
          }}
          className="rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1.5"
        >
          <option value="">All cameras ({filterFacets.cameras.total})</option>
          {filterFacets.cameras.options.map((item) => (
            <option key={item.value} value={item.value}>
              {item.label} ({item.count})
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
            {displayed.map((specimen, idx) => {
              const img800 = mediaUrlFor(specimen.images.w800, mediaBaseUrl);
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
                    <ProgressivePlateImage
                      src={img800}
                      alt={formatSpecimenAlt(specimen, taxonomy)}
                      eager={idx < 8}
                      placeholderHex={validColorHex}
                    />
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
            <div
              ref={loadMoreSentinelRef}
              className="flex flex-wrap items-center justify-center gap-3 pt-2 text-xs"
            >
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
