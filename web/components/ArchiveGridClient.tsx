"use client";

import { Fragment, type ReactNode, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import {
  PrintWaitlistForm,
  readWaitlistState,
  subscribeWaitlistState,
} from "@/components/PrintWaitlistForm";
import { IndexSelect } from "@/components/ui/IndexSelect";
import {
  type FacetAxis,
  buildFacetPath,
  facetSlug,
  facetValuesFromQuery,
  parseFacetPath,
} from "@/lib/facet-path";
import {
  BIKE_STATE_FALLBACK_OPTIONS,
  SADDLE_FACING_FALLBACK_OPTIONS,
  TIME_OF_DAY_OPTIONS,
  formatNeighborhood,
  formatSpecimenAlt,
  formatTaxonomySummary,
  formatAmsterdamTime,
  formatTagWithSource,
  labelFor,
  mediaUrlFor,
  publicSpecimenKey,
  timeOfDayFor,
} from "@/lib/format";
import {
  type Locale,
  getUiCopy,
  localizePath,
  stripLocalePrefix,
} from "@/lib/i18n";
import type { BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";

const PAGE_SIZE = 24;

type SortMode = "newest" | "oldest" | "neighborhood";

type FilterAxis = FacetAxis;

interface FacetOption {
  value: string;
  label: string;
  count: number;
}

interface FacetGroup {
  total: number;
  options: FacetOption[];
}

/** The value a specimen has on one filter axis, as the filters compare it. */
function facetValueFor(s: BundleSpecimen, axis: FacetAxis): string | null {
  switch (axis) {
    case "neighborhood":
      return formatNeighborhood(s);
    case "origin":
      return s.taxonomy.bagOrigin?.trim() || null;
    case "type":
      return s.taxonomy.bagType?.trim() || null;
    case "color":
      return s.taxonomy.bagColor?.trim() || null;
    case "brand":
      return s.taxonomy.bikeBrand?.trim() || null;
    case "integrity":
      return s.taxonomy.integrity?.trim() || null;
    case "state":
      return s.taxonomy.bikeState?.trim() || null;
    case "facing":
      return s.taxonomy.saddleFacing?.trim() || null;
    case "time":
      return timeOfDayFor(s.capturedAt);
    case "camera":
      return s.camera.profile?.trim() || null;
  }
}

function ProgressivePlateImage({
  src,
  alt,
  eager,
  placeholderHex,
  drawer,
}: {
  src: string;
  alt: string;
  eager: boolean;
  placeholderHex: string | null;
  drawer?: ReactNode;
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
        className={`relative h-full w-full object-cover transition-opacity duration-300 ${
          loaded ? "opacity-100" : "opacity-0"
        }`}
      />
      {drawer}
    </div>
  );
}

/** Interesting specimen attributes for the hover drawer. Only rows with a value. */
function machineRows(
  s: BundleSpecimen,
  taxonomy: TaxonomyCatalog,
  locale: Locale = "en"
): Array<[string, string]> {
  const isNl = locale === "nl";
  const rows: Array<[string, string]> = [];
  if (s.taxonomy.bagOrigin) {
    rows.push([
      isNl ? "Tas" : "Bag",
      labelFor(s.taxonomy.bagOrigin, taxonomy.bagOrigin, locale),
    ]);
  }
  if (s.taxonomy.bagColor) {
    rows.push([
      isNl ? "Kleur" : "Color",
      labelFor(s.taxonomy.bagColor, taxonomy.bagColor, locale),
    ]);
  }
  if (s.taxonomy.bikeBrand) {
    rows.push([
      isNl ? "Fiets" : "Bike",
      labelFor(s.taxonomy.bikeBrand, taxonomy.bikeBrand, locale),
    ]);
  }
  if (s.taxonomy.saddleFacing) {
    const arrow = s.taxonomy.saddleFacing === "right" ? "→ " : "← ";
    rows.push([
      isNl ? "Richting" : "Facing",
      arrow +
        labelFor(
          s.taxonomy.saddleFacing,
          taxonomy.saddleFacing ?? SADDLE_FACING_FALLBACK_OPTIONS,
          locale
        ),
    ]);
  }
  if (s.taxonomy.bikeState === "mounted") {
    rows.push([
      isNl ? "Status" : "State",
      labelFor(
        s.taxonomy.bikeState,
        taxonomy.bikeState ?? BIKE_STATE_FALLBACK_OPTIONS,
        locale
      ),
    ]);
  }
  const time = formatAmsterdamTime(s.capturedAt);
  if (time) rows.push([isNl ? "Tijd" : "Time", time]);
  const tokens = s.ml?.ocrTokens?.filter((t) => t.trim().length > 0) ?? [];
  if (tokens.length > 0) rows.push([isNl ? "Tekst" : "Text", tokens.slice(0, 3).join(" ")]);
  return rows;
}

function MetadataDrawer({ rows }: { rows: Array<[string, string]> }) {
  if (rows.length === 0) return null;
  return (
    <dl
      aria-hidden="true"
      className="pointer-events-none absolute inset-x-0 bottom-0 translate-y-full space-y-0.5 border-t border-[var(--line-hairline)] bg-[color-mix(in_srgb,var(--bg-surface)_58%,transparent)] px-2.5 py-2 text-[11px] leading-snug opacity-0 backdrop-blur-[3px] transition-[transform,opacity] duration-200 ease-out group-hover:translate-y-0 group-hover:opacity-100 group-focus-visible:translate-y-0 group-focus-visible:opacity-100 motion-reduce:transition-none"
    >
      {rows.map(([label, value]) => (
        <div key={label} className="flex items-baseline justify-between gap-2">
          <dt className="shrink-0 text-[var(--ink-muted)]">{label}</dt>
          <dd className="mono-meta truncate text-right text-[var(--ink-primary)]">
            {value}
          </dd>
        </div>
      ))}
    </dl>
  );
}

interface ArchiveGridClientProps {
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
  locale?: Locale;
}

export function ArchiveGridClient({
  taxonomy,
  mediaBaseUrl,
  locale = "en",
}: ArchiveGridClientProps) {
  const ui = getUiCopy(locale);
  const sortOptions: { value: SortMode; label: string }[] = [
    { value: "newest", label: ui.archive.sortOptions.newest },
    { value: "oldest", label: ui.archive.sortOptions.oldest },
    { value: "neighborhood", label: ui.archive.sortOptions.neighborhood },
  ];
  const { bundle, ready } = useLiveArchive();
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
  const [waitlistHidden, setWaitlistHidden] = useState(true);
  const [waitlistJustJoinedSlot, setWaitlistJustJoinedSlot] = useState<
    number | null
  >(null);
  const loadMoreSentinelRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    const sync = () => {
      const state = readWaitlistState();
      setWaitlistHidden(state.subscribed || state.dismissed);
    };
    sync();
    return subscribeWaitlistState(sync);
  }, []);

  const setters: Record<FacetAxis, (value: string) => void> = {
    neighborhood: setNeighborhoodFilter,
    origin: setBagOriginFilter,
    type: setBagTypeFilter,
    color: setBagColorFilter,
    brand: setBikeBrandFilter,
    integrity: setIntegrityFilter,
    state: setBikeStateFilter,
    facing: setSaddleFacingFilter,
    time: setTimeFilter,
    camera: setCameraFilter,
  };

  // Read filters from the clean path (/origin/albert-heijn) once the archive
  // has loaded, so a slug can be matched back to its value.
  useEffect(() => {
    if (filtersHydrated) return;
    const params = new URLSearchParams(window.location.search);
    const s = params.get("sort") || "";
    if (s === "newest" || s === "oldest" || s === "neighborhood") {
      setSortMode(s);
    }
    const { path: barePathname } = stripLocalePrefix(window.location.pathname);
    const slugs = parseFacetPath(barePathname) || {};
    const legacy = facetValuesFromQuery(params) || {};
    const wanted = { ...legacy, ...slugs };
    const axes = Object.keys(wanted) as FacetAxis[];
    if (axes.length > 0 && specimens.length === 0) return;
    for (const axis of axes) {
      const slug = facetSlug(wanted[axis] || "");
      const match = specimens
        .map((sp) => facetValueFor(sp, axis))
        .find((v): v is string => Boolean(v) && facetSlug(v as string) === slug);
      if (match) setters[axis](match);
    }
    setFiltersHydrated(true);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [filtersHydrated, specimens]);

  useEffect(() => {
    if (!filtersHydrated) return;
    const barePath = buildFacetPath({
      neighborhood: neighborhoodFilter,
      origin: bagOriginFilter,
      type: bagTypeFilter,
      color: bagColorFilter,
      brand: bikeBrandFilter,
      integrity: integrityFilter,
      state: bikeStateFilter,
      facing: saddleFacingFilter,
      time: timeFilter,
      camera: cameraFilter,
    });
    const path = localizePath(barePath, locale);
    const nextUrl = sortMode !== "newest" ? `${path}?sort=${sortMode}` : path;
    const currentUrl = `${window.location.pathname}${window.location.search}`;
    if (nextUrl !== currentUrl) {
      window.history.replaceState(null, "", nextUrl);
    }
  }, [
    filtersHydrated,
    locale,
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
        (id) => labelFor(id, taxonomy.bagOrigin, locale)
      ),
      bagTypes: buildFacet(
        "type",
        (s) => s.taxonomy.bagType,
        bagTypeFilter,
        (id) => labelFor(id, taxonomy.bagType, locale)
      ),
      bagColors: buildFacet(
        "color",
        (s) => s.taxonomy.bagColor,
        bagColorFilter,
        (id) => labelFor(id, taxonomy.bagColor, locale)
      ),
      bikeBrands: buildFacet(
        "brand",
        (s) => s.taxonomy.bikeBrand,
        bikeBrandFilter,
        (id) => labelFor(id, taxonomy.bikeBrand, locale)
      ),
      integrities: buildFacet(
        "integrity",
        (s) => s.taxonomy.integrity,
        integrityFilter,
        (id) => labelFor(id, taxonomy.integrity, locale)
      ),
      bikeStates: buildFacet(
        "state",
        (s) => s.taxonomy.bikeState,
        bikeStateFilter,
        (id) => labelFor(id, bikeStateOptions, locale)
      ),
      saddleFacings: buildFacet(
        "facing",
        (s) => s.taxonomy.saddleFacing,
        saddleFacingFilter,
        (id) => labelFor(id, saddleFacingOptions, locale)
      ),
      timeOfDay: buildFacet(
        "time",
        (s) => timeOfDayFor(s.capturedAt),
        timeFilter,
        (id) => labelFor(id, TIME_OF_DAY_OPTIONS, locale)
      ),
      cameras: buildFacet(
        "camera",
        (s) => s.camera.profile,
        cameraFilter,
        (id) => labelFor(id, taxonomy.cameraProfile, locale)
      ),
    };
  }, [
    specimens,
    taxonomy,
    locale,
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

  const filterFields: {
    label: string;
    value: string;
    set: (value: string) => void;
    facet: FacetGroup;
    show: boolean;
  }[] = [
    { label: ui.archive.filters.neighborhood, value: neighborhoodFilter, set: setNeighborhoodFilter, facet: filterFacets.neighborhoods, show: true },
    { label: ui.archive.filters.bagOrigin, value: bagOriginFilter, set: setBagOriginFilter, facet: filterFacets.bagOrigins, show: true },
    { label: ui.archive.filters.bagType, value: bagTypeFilter, set: setBagTypeFilter, facet: filterFacets.bagTypes, show: hasAny.bagTypes },
    { label: ui.archive.filters.color, value: bagColorFilter, set: setBagColorFilter, facet: filterFacets.bagColors, show: true },
    { label: ui.archive.filters.brand, value: bikeBrandFilter, set: setBikeBrandFilter, facet: filterFacets.bikeBrands, show: true },
    { label: ui.archive.filters.condition, value: integrityFilter, set: setIntegrityFilter, facet: filterFacets.integrities, show: hasAny.integrities },
    { label: ui.archive.filters.time, value: timeFilter, set: setTimeFilter, facet: filterFacets.timeOfDay, show: true },
    { label: ui.archive.filters.bikeState, value: bikeStateFilter, set: setBikeStateFilter, facet: filterFacets.bikeStates, show: hasAny.bikeStates },
    { label: ui.archive.filters.saddleFacing, value: saddleFacingFilter, set: setSaddleFacingFilter, facet: filterFacets.saddleFacings, show: hasAny.saddleFacings },
    { label: ui.archive.filters.camera, value: cameraFilter, set: setCameraFilter, facet: filterFacets.cameras, show: true },
  ].filter((field) => field.show || Boolean(field.value));

  const displayed = useMemo(
    () => filtered.slice(0, visibleCount),
    [filtered, visibleCount]
  );

  // Expanding, 12-aligned intervals so the inline CTA always lands between
  // full rows on 2-, 3-, and 4-column grids, and never near the very end.
  const waitlistBreakpoints = useMemo(() => {
    const spots = new Set<number>();
    const candidates = [12, 72, 168, 324];
    for (const afterCount of candidates) {
      if (filtered.length >= afterCount + 8) {
        spots.add(afterCount);
      }
    }
    return spots;
  }, [filtered.length]);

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
    if (!ready) return <section aria-hidden className="min-h-[60vh]" />;
    return (
      <section className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-10 text-center">
        <p className="text-sm text-[var(--ink-muted)]">
          {ui.archive.emptyPublished}
        </p>
      </section>
    );
  }

  return (
    <section aria-label={ui.archive.catalogAria} className="space-y-6">
      <div className="space-y-4 border-y border-[var(--line-hairline)] py-5">
        <div className="index-grid">
          {filterFields.map((field) => (
            <IndexSelect
              key={field.label}
              label={field.label}
              value={field.value}
              onChange={(value) => {
                field.set(value);
                setVisibleCount(PAGE_SIZE);
              }}
              options={field.facet.options}
              emptyLabel={ui.archive.all}
              emptyCount={field.facet.total}
            />
          ))}
          <IndexSelect
            label={ui.archive.sortLabel}
            value={sortMode}
            onChange={(value) => {
              setSortMode(value as SortMode);
              setVisibleCount(PAGE_SIZE);
            }}
            options={sortOptions}
          />
        </div>

        <div className="flex items-center justify-between gap-3">
          <span className="mono-meta text-xs text-[var(--ink-muted)]">
            {ui.archive.platesOf(filtered.length, specimens.length)}
          </span>
          {hasActiveFilters && (
            <button type="button" onClick={resetFilters} className="text-action">
              {ui.archive.clearFilters}
            </button>
          )}
        </div>
      </div>

      {filtered.length === 0 ? (
        <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-8 text-center text-sm text-[var(--ink-muted)]">
          {ui.archive.emptyFiltered}
        </div>
      ) : (
        <div className="space-y-6">
          <div className="grid grid-cols-2 gap-x-5 gap-y-8 sm:grid-cols-3 md:grid-cols-4">
            {displayed.map((specimen, idx) => {
              const img800 = mediaUrlFor(specimen.images.w800, mediaBaseUrl);
              const publicKey = publicSpecimenKey(specimen);
              const taxonomySummary = formatTaxonomySummary(
                specimen,
                taxonomy,
                " / ",
                locale
              );
              const rawHex = specimen.ml?.dominantColorHex;
              const validColorHex =
                rawHex && /^#[0-9a-fA-F]{6}$/.test(rawHex) ? rawHex : null;
              const fallbackColorLabel = specimen.taxonomy.bagColor
                ? labelFor(specimen.taxonomy.bagColor, taxonomy.bagColor, locale)
                : null;
              const secondaryLabel = taxonomySummary || fallbackColorLabel;

              const afterCount = idx + 1;
              const showInlineWaitlist =
                waitlistBreakpoints.has(afterCount) &&
                (!waitlistHidden || waitlistJustJoinedSlot === afterCount);

              return (
                <Fragment key={specimen.id}>
                  <a
                    href={localizePath(`/specimen/${publicKey}`, locale)}
                    className="group block"
                  >
                    <figure className="space-y-2.5">
                      <ProgressivePlateImage
                        src={img800}
                        alt={formatSpecimenAlt(specimen, taxonomy, locale)}
                        eager={idx < 8}
                        placeholderHex={validColorHex}
                        drawer={
                          <MetadataDrawer rows={machineRows(specimen, taxonomy, locale)} />
                        }
                      />
                      <figcaption className="space-y-0.5 text-xs">
                        <div className="flex items-baseline justify-between gap-2">
                          <span className="truncate font-medium text-[var(--ink-primary)]">
                            {formatNeighborhood(specimen, locale)}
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

                  {showInlineWaitlist && (
                    <PrintWaitlistForm
                      variant="inline"
                      slotId={`grid-${afterCount}`}
                      mediaBaseUrl={mediaBaseUrl}
                      locale={locale}
                      onSuccess={() => setWaitlistJustJoinedSlot(afterCount)}
                      onDismiss={() => setWaitlistJustJoinedSlot(null)}
                    />
                  )}
                </Fragment>
              );
            })}
          </div>

          {filtered.length > visibleCount && (
            <div
              ref={loadMoreSentinelRef}
              className="flex flex-wrap items-center justify-center gap-3 pt-2 text-xs"
            >
              <span className="mono-meta text-[var(--ink-muted)]">
                {ui.archive.showingOf(displayed.length, filtered.length)}
              </span>
              <button
                type="button"
                onClick={() => setVisibleCount((prev) => prev + PAGE_SIZE)}
                className="action"
              >
                {ui.archive.loadMore(
                  Math.min(PAGE_SIZE, filtered.length - visibleCount)
                )}
              </button>
              <button
                type="button"
                onClick={() => setVisibleCount(filtered.length)}
                className="text-action"
              >
                {ui.archive.showAll}
              </button>
            </div>
          )}
        </div>
      )}
    </section>
  );
}
