"use client";

import { useMemo, useState } from "react";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import {
  formatNeighborhood,
  formatTaxonomySummary,
  mediaUrlFor,
  publicSpecimenKey,
  sortSpecimensNewest,
} from "@/lib/format";
import {
  type MapBounds,
  type ProjectedBuurtFeature,
  projectCoordinate,
} from "@/lib/geo-projection";
import type { TaxonomyCatalog } from "@/lib/schema";

interface ProjectedMapSpecimen {
  key: string;
  id: string;
  x: number | null;
  y: number | null;
  buurtCode: string | null;
  neighborhoodLabel: string;
  taxonomySummary: string | null;
  capturedDate: string;
  thumbUrl: string;
}

interface AmsterdamMapClientProps {
  width: number;
  height: number;
  bounds: MapBounds;
  features: ProjectedBuurtFeature[];
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
}

export function AmsterdamMapClient({
  width,
  height,
  bounds,
  features,
  taxonomy,
  mediaBaseUrl,
}: AmsterdamMapClientProps) {
  const { bundle } = useLiveArchive();

  const specimens: ProjectedMapSpecimen[] = useMemo(() => {
    return sortSpecimensNewest(bundle.specimens).map((s) => {
      const hasCoords =
        typeof s.location.latitude === "number" &&
        typeof s.location.longitude === "number";
      const point = hasCoords
        ? projectCoordinate(
            s.location.latitude as number,
            s.location.longitude as number,
            bounds
          )
        : null;

      return {
        key: publicSpecimenKey(s),
        id: s.id,
        x: point ? point.x : null,
        y: point ? point.y : null,
        buurtCode: s.location.buurtCode,
        neighborhoodLabel: formatNeighborhood(s),
        taxonomySummary: formatTaxonomySummary(s, taxonomy),
        capturedDate: s.capturedAt.slice(0, 10),
        thumbUrl: mediaUrlFor(s.images.w800, mediaBaseUrl),
      };
    });
  }, [bundle.specimens, bounds, taxonomy, mediaBaseUrl]);

  const [selectedBuurtCode, setSelectedBuurtCode] = useState<string | null>(
    null
  );
  const [selectedKey, setSelectedKey] = useState<string | null>(null);
  const [showAllSidebar, setShowAllSidebar] = useState(false);
  const [hoveredBuurt, setHoveredBuurt] =
    useState<ProjectedBuurtFeature | null>(null);

  const countsByBuurt = useMemo(() => {
    const map = new Map<string, number>();
    for (const item of specimens) {
      if (!item.buurtCode) continue;
      map.set(item.buurtCode, (map.get(item.buurtCode) || 0) + 1);
    }
    return map;
  }, [specimens]);

  const maxBuurtCount = useMemo(() => {
    let max = 1;
    for (const c of countsByBuurt.values()) {
      if (c > max) max = c;
    }
    return max;
  }, [countsByBuurt]);

  const visibleSpecimens = useMemo(() => {
    if (selectedKey) {
      return specimens.filter((s) => s.key === selectedKey);
    }
    if (selectedBuurtCode) {
      return specimens.filter((s) => s.buurtCode === selectedBuurtCode);
    }
    return specimens;
  }, [specimens, selectedBuurtCode, selectedKey]);

  const sidebarSpecimens = showAllSidebar
    ? visibleSpecimens
    : visibleSpecimens.slice(0, 24);

  const selectedBuurtFeature = useMemo(() => {
    if (!selectedBuurtCode) return null;
    return features.find((f) => f.buurtCode === selectedBuurtCode) || null;
  }, [features, selectedBuurtCode]);

  function fillForBuurt(code: string): string {
    if (selectedBuurtCode === code) return "#1c4e80";
    const count = countsByBuurt.get(code) || 0;
    if (count === 0) return "#eceae2";
    const ratio = count / maxBuurtCount;
    if (ratio > 0.66) return "#2f6ea6";
    if (ratio > 0.33) return "#6b9cc7";
    return "#b6cee3";
  }

  return (
    <div className="grid gap-6 lg:grid-cols-[1fr_320px]">
      <div className="space-y-3">
        <div className="relative overflow-hidden rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-3">
          <svg
            viewBox={`0 0 ${width} ${height}`}
            role="img"
            aria-label="Amsterdam electric bike map"
            className="h-auto w-full"
          >
            <g>
              {features.map((feature) => (
                <path
                  key={feature.buurtCode}
                  d={feature.pathData}
                  fill={fillForBuurt(feature.buurtCode)}
                  stroke="#ffffff"
                  strokeWidth={0.6}
                  className="cursor-pointer transition-opacity hover:opacity-85"
                  onMouseEnter={() => setHoveredBuurt(feature)}
                  onMouseLeave={() => setHoveredBuurt(null)}
                  onClick={() => {
                    setSelectedKey(null);
                    setSelectedBuurtCode((prev) =>
                      prev === feature.buurtCode ? null : feature.buurtCode
                    );
                  }}
                />
              ))}
            </g>

            <g>
              {specimens.map((item) => {
                if (item.x === null || item.y === null) return null;
                const isSelected = selectedKey === item.key;
                return (
                  <circle
                    key={item.id}
                    cx={item.x}
                    cy={item.y}
                    r={isSelected ? 6 : 3.8}
                    fill={isSelected ? "#d97706" : "#181816"}
                    stroke="#ffffff"
                    strokeWidth={1.2}
                    className="cursor-pointer"
                    onClick={() => {
                      setSelectedBuurtCode(item.buurtCode);
                      setSelectedKey(item.key);
                    }}
                  >
                    <title>
                      {item.neighborhoodLabel} ({item.capturedDate})
                    </title>
                  </circle>
                );
              })}
            </g>
          </svg>

          <div className="mono-meta mt-2 flex flex-wrap items-center justify-between gap-2 text-xs text-[var(--ink-muted)]">
            <span>
              {hoveredBuurt
                ? `${hoveredBuurt.wijkName} / ${hoveredBuurt.buurtName} (${countsByBuurt.get(hoveredBuurt.buurtCode) || 0})`
                : "Click a neighborhood or marker to filter."}
            </span>
            {(selectedBuurtCode || selectedKey) && (
              <button
                type="button"
                onClick={() => {
                  setSelectedBuurtCode(null);
                  setSelectedKey(null);
                }}
                className="rounded border border-[var(--line-hairline)] px-2 py-0.5 text-[var(--ink-primary)] hover:border-[var(--ink-primary)]"
              >
                Clear selection
              </button>
            )}
          </div>
        </div>
      </div>

      <aside className="space-y-4">
        <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
          <h2 className="text-sm font-semibold">
            {selectedBuurtFeature
              ? `${selectedBuurtFeature.wijkName} / ${selectedBuurtFeature.buurtName}`
              : "Recent sightings"}
          </h2>
          <p className="mono-meta mt-1 text-xs text-[var(--ink-muted)]">
            {specimens.length} plates
          </p>

          {sidebarSpecimens.length === 0 ? (
            <p className="mt-4 text-xs text-[var(--ink-muted)]">
              No published sightings in this selection.
            </p>
          ) : (
            <div className="mt-4 space-y-3">
              <ul className="space-y-3">
                {sidebarSpecimens.map((item) => (
                  <li key={item.id}>
                    <a
                      href={`/specimen/${item.key}`}
                      className="flex items-center gap-3 rounded border border-transparent p-1.5 transition-colors hover:border-[var(--line-hairline)]"
                    >
                      <img
                        src={item.thumbUrl}
                        alt={`${item.neighborhoodLabel} (${item.capturedDate})`}
                        className="h-14 w-11 rounded-sm border border-[var(--line-hairline)] object-cover"
                      />
                      <div className="min-w-0 text-xs">
                        <p className="truncate font-medium text-[var(--ink-primary)]">
                          {item.neighborhoodLabel}
                        </p>
                        <p className="mono-meta text-[11px] text-[var(--ink-muted)]">
                          {item.capturedDate}
                        </p>
                        {item.taxonomySummary !== null && (
                          <p className="truncate text-[var(--ink-muted)]">
                            {item.taxonomySummary}
                          </p>
                        )}
                      </div>
                    </a>
                  </li>
                ))}
              </ul>
              {visibleSpecimens.length > 24 && (
                <button
                  type="button"
                  onClick={() => setShowAllSidebar((prev) => !prev)}
                  className="w-full rounded border border-[var(--line-hairline)] bg-[var(--bg-paper)] px-2.5 py-1.5 text-xs hover:border-[var(--ink-primary)]"
                >
                  {showAllSidebar
                    ? "Show fewer"
                    : `Show all (${visibleSpecimens.length})`}
                </button>
              )}
            </div>
          )}
        </div>
      </aside>
    </div>
  );
}
