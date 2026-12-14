"use client";

import "leaflet/dist/leaflet.css";
import type * as LeafletNS from "leaflet";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import {
  formatNeighborhood,
  formatTaxonomySummary,
  mediaUrlFor,
  publicSpecimenKey,
  sortSpecimensNewest,
} from "@/lib/format";
import { type Locale, getUiCopy, localizePath } from "@/lib/i18n";
import type { TaxonomyCatalog } from "@/lib/schema";

interface MapSpecimen {
  key: string;
  id: string;
  lat: number | null;
  lon: number | null;
  buurtCode: string | null;
  buurtName: string | null;
  wijkName: string | null;
  stadsdeelName: string | null;
  neighborhoodLabel: string;
  taxonomySummary: string | null;
  bagColorHex: string | null;
  capturedDate: string;
  thumbUrl: string;
}

interface RawBuurtFeature {
  buurtCode: string | null;
  buurtName: string | null;
  wijkCode: string | null;
  wijkName: string | null;
  stadsdeelName: string | null;
  polygons: number[][][][];
}

interface RawBuurtFile {
  features: RawBuurtFeature[];
}

interface AmsterdamMapClientProps {
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
  locale?: Locale;
}

const CENTRAL_AMSTERDAM: [number, number] = [52.369, 4.889];
const CENTRAL_ZOOM = 14;
const CITY_ZOOM = 12;

interface MapSpot {
  spotKey: string;
  lat: number;
  lon: number;
  items: MapSpecimen[];
}

function coordSpotKey(lat: number, lon: number): string {
  return `${lat.toFixed(6)},${lon.toFixed(6)}`;
}

function bubbleRadius(count: number, isSelected: boolean): number {
  if (count <= 1) return isSelected ? 7.5 : 5;
  const base = Math.min(14, 5 + Math.sqrt(count - 1) * 2.5);
  return isSelected ? base + 2 : base;
}

function validHex(value: string | null | undefined): string | null {
  if (!value) return null;
  return /^#[0-9a-fA-F]{6}$/.test(value) ? value : null;
}

function escapeTooltip(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;");
}

function trimmedCoordBounds(
  coords: Array<{ lat: number; lon: number }>,
  trimQuantile: boolean
): [[number, number], [number, number]] | null {
  if (coords.length === 0) return null;
  if (coords.length === 1) {
    return [
      [coords[0].lat, coords[0].lon],
      [coords[0].lat, coords[0].lon],
    ];
  }

  const lats = coords.map((c) => c.lat).sort((a, b) => a - b);
  const lons = coords.map((c) => c.lon).sort((a, b) => a - b);

  if (trimQuantile && coords.length >= 10) {
    const lo = Math.floor(coords.length * 0.02);
    const hi = Math.max(lo, Math.ceil(coords.length * 0.98) - 1);
    return [
      [lats[lo], lons[lo]],
      [lats[hi], lons[hi]],
    ];
  }

  return [
    [lats[0], lons[0]],
    [lats[lats.length - 1], lons[lons.length - 1]],
  ];
}

export function AmsterdamMapClient({
  taxonomy,
  mediaBaseUrl,
  locale = "en",
}: AmsterdamMapClientProps) {
  const ui = getUiCopy(locale);
  const { bundle } = useLiveArchive();

  const specimens: MapSpecimen[] = useMemo(() => {
    return sortSpecimensNewest(bundle.specimens).map((s) => {
      const hasCoords =
        typeof s.location.latitude === "number" &&
        typeof s.location.longitude === "number";
      return {
        key: publicSpecimenKey(s),
        id: s.id,
        lat: hasCoords ? (s.location.latitude as number) : null,
        lon: hasCoords ? (s.location.longitude as number) : null,
        buurtCode: s.location.buurtCode,
        buurtName: s.location.buurtName,
        wijkName: s.location.wijkName,
        stadsdeelName: s.location.stadsdeelName,
        neighborhoodLabel: formatNeighborhood(s, locale),
        taxonomySummary: formatTaxonomySummary(s, taxonomy, " / ", locale),
        bagColorHex: validHex(s.ml?.dominantColorHex),
        capturedDate: s.capturedAt.slice(0, 10),
        thumbUrl: mediaUrlFor(s.images.w800, mediaBaseUrl),
      };
    });
  }, [bundle.specimens, taxonomy, mediaBaseUrl, locale]);

  const mappedSpecimens = useMemo(
    () => specimens.filter((s) => s.lat !== null && s.lon !== null),
    [specimens]
  );

  const districtCounts = useMemo(() => {
    const counts = new Map<string, number>();
    for (const item of mappedSpecimens) {
      const name = item.stadsdeelName || "Amsterdam";
      counts.set(name, (counts.get(name) || 0) + 1);
    }
    return [...counts.entries()].sort((a, b) =>
      a[1] === b[1] ? a[0].localeCompare(b[0]) : b[1] - a[1]
    );
  }, [mappedSpecimens]);

  const countsByBuurt = useMemo(() => {
    const map = new Map<string, number>();
    for (const item of specimens) {
      if (!item.buurtCode) continue;
      map.set(item.buurtCode, (map.get(item.buurtCode) || 0) + 1);
    }
    return map;
  }, [specimens]);

  const [selectedDistrict, setSelectedDistrict] = useState<string | null>(null);
  const [selectedBuurtCode, setSelectedBuurtCode] = useState<string | null>(
    null
  );
  const [selectedSpotKey, setSelectedSpotKey] = useState<string | null>(null);
  const [selectedKey, setSelectedKey] = useState<string | null>(null);
  const [showAllSidebar, setShowAllSidebar] = useState(false);

  const [basemapMode, setBasemapMode] = useState<"light" | "dark">("light");
  const [pinColorMode, setPinColorMode] = useState<"bag" | "neutral">("bag");
  const [showNeighborhoods, setShowNeighborhoods] = useState(false);
  const [neighborhoodData, setNeighborhoodData] =
    useState<RawBuurtFile | null>(null);
  const [loadingNeighborhoods, setLoadingNeighborhoods] = useState(false);
  const [neighborhoodError, setNeighborhoodError] = useState<string | null>(
    null
  );
  const [hoveredBuurt, setHoveredBuurt] = useState<{
    code: string;
    wijkName: string;
    buurtName: string;
  } | null>(null);
  const [mapReady, setMapReady] = useState(false);

  const mapContainerRef = useRef<HTMLDivElement | null>(null);
  const leafletRef = useRef<typeof LeafletNS | null>(null);
  const mapRef = useRef<LeafletNS.Map | null>(null);
  const tileLayerRef = useRef<LeafletNS.TileLayer | null>(null);
  const buurtLayerRef = useRef<LeafletNS.GeoJSON | null>(null);
  const markerLayerRef = useRef<LeafletNS.LayerGroup | null>(null);
  const hasInitialAutoFitRef = useRef(false);
  const pendingPlateKeyRef = useRef<string | null>(null);
  const manualBasemapOverrideRef = useRef(false);

  const districtSpecimens = useMemo(() => {
    if (!selectedDistrict) return specimens;
    return specimens.filter(
      (s) => (s.stadsdeelName || "Amsterdam") === selectedDistrict
    );
  }, [specimens, selectedDistrict]);

  const visibleSpecimens = useMemo(() => {
    if (selectedKey) {
      return specimens.filter((s) => s.key === selectedKey);
    }
    if (selectedSpotKey) {
      return districtSpecimens.filter(
        (s) =>
          s.lat !== null &&
          s.lon !== null &&
          coordSpotKey(s.lat, s.lon) === selectedSpotKey
      );
    }
    if (selectedBuurtCode) {
      return districtSpecimens.filter((s) => s.buurtCode === selectedBuurtCode);
    }
    return districtSpecimens;
  }, [
    specimens,
    districtSpecimens,
    selectedBuurtCode,
    selectedKey,
    selectedSpotKey,
  ]);

  const sidebarSpecimens = showAllSidebar
    ? visibleSpecimens
    : visibleSpecimens.slice(0, 24);

  const selectedBuurtTitle = useMemo(() => {
    if (!selectedBuurtCode) return null;
    if (neighborhoodData) {
      const feature = neighborhoodData.features.find(
        (f, i) => (f.buurtCode || `B-${i}`) === selectedBuurtCode
      );
      if (feature) {
        return feature.wijkName || "Amsterdam";
      }
    }
    const sample = specimens.find((s) => s.buurtCode === selectedBuurtCode);
    return sample ? sample.neighborhoodLabel : selectedBuurtCode;
  }, [selectedBuurtCode, neighborhoodData, specimens]);

  const fitMapToList = useCallback(
    (list: MapSpecimen[], trimQuantile: boolean) => {
      const map = mapRef.current;
      if (!map) return;

      const coords = list
        .filter((s) => s.lat !== null && s.lon !== null)
        .map((s) => ({ lat: s.lat as number, lon: s.lon as number }));

      const bounds = trimmedCoordBounds(coords, trimQuantile);
      if (!bounds) {
        map.setView(CENTRAL_AMSTERDAM, CENTRAL_ZOOM);
        return;
      }

      if (
        bounds[0][0] === bounds[1][0] &&
        bounds[0][1] === bounds[1][1]
      ) {
        map.setView(bounds[0], 15);
        return;
      }

      map.fitBounds(bounds, { padding: [32, 32], maxZoom: 15 });
    },
    []
  );

  // Mount Leaflet map once on client.
  useEffect(() => {
    let cancelled = false;
    let mapInstance: LeafletNS.Map | null = null;

    const mediaQuery =
      typeof window !== "undefined" && typeof window.matchMedia === "function"
        ? window.matchMedia("(prefers-color-scheme: dark)")
        : null;
    if (mediaQuery) {
      setBasemapMode(mediaQuery.matches ? "dark" : "light");
    }
    const onColorSchemeChange = (event: MediaQueryListEvent) => {
      if (!manualBasemapOverrideRef.current) {
        setBasemapMode(event.matches ? "dark" : "light");
      }
    };
    mediaQuery?.addEventListener("change", onColorSchemeChange);

    if (typeof window !== "undefined") {
      const plateParam =
        new URLSearchParams(window.location.search)
          .get("plate")
          ?.trim()
          .toLowerCase() || null;
      pendingPlateKeyRef.current = plateParam;
    }

    import("leaflet").then((mod) => {
      const L = (mod.default ?? mod) as unknown as typeof LeafletNS;
      if (cancelled || !mapContainerRef.current) return;

      leafletRef.current = L;
      const map = L.map(mapContainerRef.current, {
        preferCanvas: true,
        center: CENTRAL_AMSTERDAM,
        zoom: CENTRAL_ZOOM,
        minZoom: 11,
        maxZoom: 18,
      });

      mapInstance = map;
      mapRef.current = map;
      markerLayerRef.current = L.layerGroup().addTo(map);
      setMapReady(true);
    });

    return () => {
      cancelled = true;
      mediaQuery?.removeEventListener("change", onColorSchemeChange);
      setMapReady(false);
      hasInitialAutoFitRef.current = false;
      tileLayerRef.current = null;
      buurtLayerRef.current = null;
      markerLayerRef.current = null;
      if (mapInstance) {
        mapInstance.remove();
        mapInstance = null;
      }
      mapRef.current = null;
      leafletRef.current = null;
    };
  }, []);

  // Attach Dutch Kadaster / PDOK basemap tiles once the Leaflet map is ready.
  useEffect(() => {
    const L = leafletRef.current;
    const map = mapRef.current;
    if (!mapReady || !L || !map || tileLayerRef.current) return;

    tileLayerRef.current = L.tileLayer(
      "https://service.pdok.nl/brt/achtergrondkaart/wmts/v2_0/grijs/EPSG:3857/{z}/{x}/{y}.png",
      {
        attribution: "&copy; Kadaster / PDOK",
        maxNativeZoom: 18,
        maxZoom: 19,
        detectRetina: true,
      }
    ).addTo(map);

    if (buurtLayerRef.current) {
      buurtLayerRef.current.bringToBack();
      tileLayerRef.current.bringToBack();
    }
  }, [mapReady]);

  // Lazy-fetch optional neighborhood GeoJSON when toggled on.
  useEffect(() => {
    if (!showNeighborhoods || neighborhoodData || loadingNeighborhoods) return;

    let cancelled = false;
    setLoadingNeighborhoods(true);
    setNeighborhoodError(null);

    fetch("/data/amsterdam-buurten.json")
      .then((res) => {
        if (!res.ok) {
          throw new Error(`HTTP ${res.status}`);
        }
        return res.json() as Promise<RawBuurtFile>;
      })
      .then((data) => {
        if (!cancelled) {
          setNeighborhoodData(data);
        }
      })
      .catch(() => {
        if (!cancelled) {
          setNeighborhoodError(ui.map.outlinesError);
        }
      })
      .finally(() => {
        if (!cancelled) {
          setLoadingNeighborhoods(false);
        }
      });

    return () => {
      cancelled = true;
    };
  }, [showNeighborhoods, neighborhoodData, loadingNeighborhoods]);

  // Render or remove optional translucent neighborhood outlines.
  useEffect(() => {
    const L = leafletRef.current;
    const map = mapRef.current;
    if (!mapReady || !L || !map) return;

    if (buurtLayerRef.current) {
      map.removeLayer(buurtLayerRef.current);
      buurtLayerRef.current = null;
    }

    if (!showNeighborhoods || !neighborhoodData) {
      setHoveredBuurt(null);
      return;
    }

    const geoFeatures = neighborhoodData.features.map((f, index) => ({
      type: "Feature" as const,
      properties: {
        code: f.buurtCode || `B-${index}`,
        buurtName: f.buurtName || "Unknown",
        wijkName: f.wijkName || "Unknown",
      },
      geometry: {
        type: "MultiPolygon" as const,
        coordinates: f.polygons,
      },
    }));

    const collection = {
      type: "FeatureCollection" as const,
      features: geoFeatures,
    };

    const layer = L.geoJSON(collection, {
      style: (feature) => {
        const code = String(feature?.properties?.code || "");
        const count = countsByBuurt.get(code) || 0;
        const isSelected = selectedBuurtCode === code;

        if (isSelected) {
          const activeColor = basemapMode === "dark" ? "#60a5fa" : "#1c4e80";
          return {
            color: activeColor,
            weight: 2,
            opacity: 0.95,
            fillColor: activeColor,
            fillOpacity: 0.22,
          };
        }

        if (count > 0) {
          return {
            color: basemapMode === "dark" ? "#7ea8d8" : "#2f6ea6",
            weight: 1,
            opacity: 0.72,
            fillColor: basemapMode === "dark" ? "#60a5fa" : "#2f6ea6",
            fillOpacity: 0.14,
          };
        }

        return {
          color: basemapMode === "dark" ? "#64748b" : "#78716c",
          weight: 0.65,
          opacity: 0.35,
          fillOpacity: 0,
        };
      },
      onEachFeature: (feature, featureLayer) => {
        const props = feature?.properties as
          | { code?: string; buurtName?: string; wijkName?: string }
          | undefined;
        const code = props?.code || "";
        const buurtName = props?.buurtName || "Unknown";
        const wijkName = props?.wijkName || "Unknown";

        featureLayer.on({
          mouseover: () => {
            setHoveredBuurt({ code, buurtName, wijkName });
          },
          mouseout: () => {
            setHoveredBuurt((prev) => (prev?.code === code ? null : prev));
          },
          click: () => {
            setSelectedKey(null);
            setSelectedSpotKey(null);
            setShowAllSidebar(false);
            setSelectedBuurtCode((prev) => (prev === code ? null : code));
          },
        });
      },
    }).addTo(map);

    buurtLayerRef.current = layer;
    layer.bringToBack();
    tileLayerRef.current?.bringToBack();
  }, [
    mapReady,
    showNeighborhoods,
    neighborhoodData,
    selectedBuurtCode,
    basemapMode,
    countsByBuurt,
  ]);

  // Sync sighting markers and perform one-time central auto-fit on initial data load.
  useEffect(() => {
    const L = leafletRef.current;
    const map = mapRef.current;
    const group = markerLayerRef.current;
    if (!mapReady || !L || !map || !group) return;

    group.clearLayers();

    const mappedInView = districtSpecimens.filter(
      (s) => s.lat !== null && s.lon !== null
    );

    const spotsByKey = new Map<string, MapSpot>();
    for (const item of mappedInView) {
      const lat = item.lat as number;
      const lon = item.lon as number;
      const spotKey = coordSpotKey(lat, lon);
      const existing = spotsByKey.get(spotKey);
      if (existing) {
        existing.items.push(item);
      } else {
        spotsByKey.set(spotKey, { spotKey, lat, lon, items: [item] });
      }
    }

    // Draw larger spots first so smaller nearby markers remain easy to click.
    const spots = [...spotsByKey.values()].sort(
      (a, b) => b.items.length - a.items.length
    );

    for (const spot of spots) {
      const lead = spot.items[0];
      const count = spot.items.length;
      const isSelected =
        selectedSpotKey === spot.spotKey ||
        (selectedKey !== null &&
          spot.items.some((item) => item.key === selectedKey));
      const stroke = basemapMode === "dark" ? "#0b0b0b" : "#ffffff";
      const fillColor = isSelected
        ? basemapMode === "dark"
          ? "#f59e0b"
          : "#d97706"
        : pinColorMode === "bag" && lead.bagColorHex
          ? lead.bagColorHex
          : basemapMode === "dark"
            ? "#60a5fa"
            : "#1c4e80";

      const marker = L.circleMarker([spot.lat, spot.lon], {
        radius: bubbleRadius(count, isSelected),
        color: stroke,
        weight: isSelected ? 2 : 1.3,
        fillColor,
        fillOpacity: isSelected ? 1 : count > 1 ? 0.85 : 0.9,
      });

      const tooltipHtml =
        count > 1
          ? escapeTooltip(ui.map.tooltipSightings(count, lead.neighborhoodLabel)) +
            `<br>${escapeTooltip(ui.map.tooltipLatest(lead.capturedDate))}`
          : escapeTooltip(`${lead.neighborhoodLabel} (${lead.capturedDate})`) +
            (lead.taxonomySummary
              ? `<br>${escapeTooltip(lead.taxonomySummary)}`
              : "");
      marker.bindTooltip(tooltipHtml, {
        direction: "top",
        offset: [0, -6],
      });

      marker.on("click", () => {
        setSelectedBuurtCode(lead.buurtCode);
        if (count === 1) {
          setSelectedSpotKey(null);
          setSelectedKey(lead.key);
        } else {
          setSelectedKey(null);
          setSelectedSpotKey(spot.spotKey);
        }
        setShowAllSidebar(false);
      });

      marker.addTo(group);
      if (isSelected) {
        marker.bringToFront();
      }
    }

    if (pendingPlateKeyRef.current && specimens.length > 0) {
      const targetKey = pendingPlateKeyRef.current;
      pendingPlateKeyRef.current = null;
      const match = specimens.find((s) => s.key.toLowerCase() === targetKey);
      if (match) {
        hasInitialAutoFitRef.current = true;
        setSelectedSpotKey(null);
        setSelectedKey(match.key);
        setSelectedBuurtCode(match.buurtCode);
        setShowAllSidebar(false);
        if (match.lat !== null && match.lon !== null) {
          map.setView([match.lat, match.lon], 16);
        }
        return;
      }
    }

    if (mappedSpecimens.length > 0 && !hasInitialAutoFitRef.current) {
      hasInitialAutoFitRef.current = true;
      fitMapToList(mappedSpecimens, true);
    }
  }, [
    mapReady,
    specimens,
    districtSpecimens,
    mappedSpecimens,
    selectedKey,
    selectedSpotKey,
    pinColorMode,
    basemapMode,
    fitMapToList,
  ]);

  function handleSelectDistrict(name: string | null) {
    setSelectedDistrict(name);
    setSelectedBuurtCode(null);
    setSelectedSpotKey(null);
    setSelectedKey(null);
    setShowAllSidebar(false);

    const nextList = name
      ? mappedSpecimens.filter((s) => (s.stadsdeelName || "Amsterdam") === name)
      : mappedSpecimens;
    fitMapToList(nextList, name === null);
  }

  return (
    <div className="grid gap-6 lg:grid-cols-[1fr_320px]">
      <div className="space-y-3">
        <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-3">
          <div className="mb-4 flex flex-col gap-3">
            <div className="flex flex-wrap items-baseline gap-x-4 gap-y-1.5">
              <button
                type="button"
                onClick={() => handleSelectDistrict(null)}
                aria-pressed={selectedDistrict === null}
                className="choice"
              >
                {ui.map.all}
                <span className="choice-count">{mappedSpecimens.length}</span>
              </button>
              {districtCounts.map(([name, count]) => {
                const active = selectedDistrict === name;
                return (
                  <button
                    key={name}
                    type="button"
                    onClick={() =>
                      handleSelectDistrict(active ? null : name)
                    }
                    aria-pressed={active}
                    className="choice"
                  >
                    {name}
                    <span className="choice-count">{count}</span>
                  </button>
                );
              })}
            </div>

            <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
              <button
                type="button"
                onClick={() => fitMapToList(districtSpecimens, false)}
                className="action"
              >
                {ui.map.fitSightings}
              </button>
              <button
                type="button"
                onClick={() => mapRef.current?.setView(CENTRAL_AMSTERDAM, CITY_ZOOM)}
                className="action"
              >
                {ui.map.cityView}
              </button>
              <button
                type="button"
                onClick={() =>
                  setPinColorMode((prev) =>
                    prev === "bag" ? "neutral" : "bag"
                  )
                }
                aria-pressed={pinColorMode === "bag"}
                className="toggle"
              >
                {ui.map.bagColors}
              </button>
              <button
                type="button"
                onClick={() => setShowNeighborhoods((prev) => !prev)}
                aria-pressed={showNeighborhoods}
                className="toggle"
              >
                {ui.map.neighborhoods}
              </button>
              <button
                type="button"
                onClick={() => {
                  manualBasemapOverrideRef.current = true;
                  setBasemapMode((prev) => (prev === "light" ? "dark" : "light"));
                }}
                aria-pressed={basemapMode === "dark"}
                className="toggle"
              >
                {ui.map.darkMap}
              </button>
            </div>
          </div>

          <div
            className={`relative h-[520px] w-full overflow-hidden rounded border border-[var(--line-hairline)] bg-[var(--bg-paper)] ${
              basemapMode === "dark" ? "dry-map-dark" : ""
            }`}
            role="region"
            aria-label={ui.map.mapRegionAria}
          >
            <div ref={mapContainerRef} className="h-full w-full" />
            {!mapReady && (
              <div className="pointer-events-none absolute inset-0 flex items-center justify-center text-xs text-[var(--ink-muted)]">
                {ui.map.loadingMap}
              </div>
            )}
          </div>

          <div className="mono-meta mt-2 flex flex-wrap items-center justify-between gap-2 text-xs text-[var(--ink-muted)]">
            <span>
              {neighborhoodError
                ? neighborhoodError
                : loadingNeighborhoods
                  ? ui.map.loadingOutlines
                  : hoveredBuurt
                    ? `${hoveredBuurt.wijkName} (${countsByBuurt.get(hoveredBuurt.code) || 0})`
                    : ui.map.hint}
            </span>
            {(selectedDistrict ||
              selectedBuurtCode ||
              selectedSpotKey ||
              selectedKey) && (
              <button
                type="button"
                onClick={() => {
                  setSelectedDistrict(null);
                  setSelectedBuurtCode(null);
                  setSelectedSpotKey(null);
                  setSelectedKey(null);
                  setShowAllSidebar(false);
                  if (typeof window !== "undefined" && window.location.search) {
                    window.history.replaceState(
                      null,
                      "",
                      localizePath("/map", locale)
                    );
                  }
                }}
                className="text-action"
              >
                {ui.map.clearSelection}
              </button>
            )}
          </div>
        </div>
      </div>

      <aside className="space-y-4">
        <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
          <h2 className="text-sm font-semibold">
            {selectedBuurtTitle
              ? selectedBuurtTitle
              : selectedDistrict
                ? ui.map.districtSightings(selectedDistrict)
                : ui.map.recentSightings}
          </h2>
          <p className="mono-meta mt-1 text-xs text-[var(--ink-muted)]">
            {ui.archive.platesOf(visibleSpecimens.length, specimens.length)}
          </p>

          {sidebarSpecimens.length === 0 ? (
            <p className="mt-4 text-xs text-[var(--ink-muted)]">
              {ui.map.noSightings}
            </p>
          ) : (
            <div className="mt-4 space-y-3">
              <ul className="space-y-3">
                {sidebarSpecimens.map((item) => (
                  <li key={item.id}>
                    <a
                      href={localizePath(`/specimen/${item.key}`, locale)}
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
                  className="action w-full"
                >
                  {showAllSidebar
                    ? ui.map.showFewer
                    : ui.map.showAllCount(visibleSpecimens.length)}
                </button>
              )}
            </div>
          )}
        </div>
      </aside>
    </div>
  );
}
