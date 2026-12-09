"use client";

import { useEffect, useMemo, useState } from "react";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import { IndexSelect } from "@/components/ui/IndexSelect";
import {
  formatNeighborhood,
  formatSpecimenAlt,
  labelFor,
  mediaUrlFor,
} from "@/lib/format";
import siteCopy from "@/lib/site-copy.json";
import type { BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";

/*
 * Style study at /style (noindex, not linked). Every option renders the real
 * archive so mz can compare directions and send back the query string.
 * The winning options move into globals.css and docs/07-style-guide.md;
 * the losers are deleted with this page.
 */

type Tokens = {
  paper: string;
  surface: string;
  ink: string;
  muted: string;
  line: string;
  accent: string;
};

const PALETTES: Record<
  string,
  { name: string; note: string; light: Tokens; dark: Tokens }
> = {
  neutral: {
    name: "Gallery neutral",
    note: "Shipped now. No hue at all; the bags are the only color.",
    light: { paper: "#fafafa", surface: "#ffffff", ink: "#111111", muted: "#6b6b6b", line: "#e2e2e2", accent: "#111111" },
    dark: { paper: "#0b0b0b", surface: "#161616", ink: "#ededed", muted: "#8a8a8a", line: "#2a2a2a", accent: "#ededed" },
  },
  red: {
    name: "Newsprint red",
    note: "Cool grey and black with one signal red for active state.",
    light: { paper: "#f1f1f1", surface: "#ffffff", ink: "#141414", muted: "#6e6e6e", line: "#d8d8d8", accent: "#e0301e" },
    dark: { paper: "#141414", surface: "#1d1d1d", ink: "#f2f2f2", muted: "#8f8f8f", line: "#2e2e2e", accent: "#ff5141" },
  },
  canal: {
    name: "Canal green",
    note: "Green-grey water tones, dark canal green at night.",
    light: { paper: "#eef1ee", surface: "#f8faf8", ink: "#102018", muted: "#5b6b62", line: "#d3dcd6", accent: "#1f6b4a" },
    dark: { paper: "#0c1410", surface: "#132019", ink: "#e3ebe6", muted: "#8ea197", line: "#22332a", accent: "#6fcf97" },
  },
  orange: {
    name: "Safety orange",
    note: "Pure black and white with safety orange, like rain gear.",
    light: { paper: "#ffffff", surface: "#f4f4f4", ink: "#000000", muted: "#5c5c5c", line: "#d0d0d0", accent: "#ff4f00" },
    dark: { paper: "#000000", surface: "#101010", ink: "#ffffff", muted: "#9a9a9a", line: "#262626", accent: "#ff6a1a" },
  },
};

const SYSTEM_SANS = "ui-sans-serif, system-ui, sans-serif";
const SYSTEM_MONO = "ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace";

const TYPES: Record<
  string,
  {
    name: string;
    note: string;
    display: string;
    body: string;
    mono: string;
    titleWeight: number;
    titleTracking: string;
    titleScale: number;
  }
> = {
  system: {
    name: "System sans",
    note: "Shipped now. SF Pro on Apple devices and system mono.",
    display: SYSTEM_SANS,
    body: SYSTEM_SANS,
    mono: SYSTEM_MONO,
    titleWeight: 600,
    titleTracking: "-0.02em",
    titleScale: 1,
  },
  field: {
    name: "Field guide",
    note: "Newsreader serif throughout, IBM Plex Mono for labels.",
    display: "'Newsreader', Georgia, serif",
    body: "'Newsreader', Georgia, serif",
    mono: `'IBM Plex Mono', ${SYSTEM_MONO}`,
    titleWeight: 500,
    titleTracking: "-0.01em",
    titleScale: 1.1,
  },
  grotesk: {
    name: "Heavy grotesk",
    note: "Archivo at extra bold for titles, JetBrains Mono for labels.",
    display: `'Archivo', ${SYSTEM_SANS}`,
    body: `'Archivo', ${SYSTEM_SANS}`,
    mono: `'JetBrains Mono', ${SYSTEM_MONO}`,
    titleWeight: 800,
    titleTracking: "-0.035em",
    titleScale: 1.15,
  },
  editorial: {
    name: "Editorial serif",
    note: "Instrument Serif titles over Inter text, DM Mono for labels.",
    display: "'Instrument Serif', Georgia, serif",
    body: `'Inter', ${SYSTEM_SANS}`,
    mono: `'DM Mono', ${SYSTEM_MONO}`,
    titleWeight: 400,
    titleTracking: "-0.01em",
    titleScale: 1.35,
  },
};

const STUDY_FONTS =
  "https://fonts.googleapis.com/css2?family=Newsreader:opsz,wght@6..72,400;6..72,500&family=IBM+Plex+Mono:wght@400;500&family=Archivo:wght@400;500;800&family=JetBrains+Mono:wght@400;500&family=Instrument+Serif&family=Inter:wght@400;500;600&family=DM+Mono:wght@400;500&display=swap";

const CONTROLS: Record<string, { name: string; note: string }> = {
  index: { name: "Index fields", note: "Shipped now. Label over a dropdown on a rule." },
  sentence: { name: "Sentence", note: "One caption with tappable words." },
  open: { name: "Open index", note: "Every value visible with counts, like a book index." },
  chips: { name: "Chips and panels", note: "Axis chips that open styled panels with swatches." },
};

const FRAMES: Record<string, string> = {
  hairline: "Hairline",
  none: "No frame",
  mat: "Mat",
};

const CORNERS: Record<string, string> = { "0": "Square", "2": "2px", "8": "8px" };
const DENSITY: Record<string, string> = { "3": "3 across", "4": "4 across", "6": "6 across" };
const MODES: Record<string, string> = { system: "System", light: "Light", dark: "Dark" };

type Choice = {
  palette: string;
  type: string;
  controls: string;
  frame: string;
  corners: string;
  density: string;
  mode: string;
};

const DEFAULT_CHOICE: Choice = {
  palette: "neutral",
  type: "system",
  controls: "index",
  frame: "hairline",
  corners: "2",
  density: "4",
  mode: "system",
};

const GROUPS: { key: keyof Choice; label: string; options: Record<string, string> }[] = [
  { key: "palette", label: "Color", options: Object.fromEntries(Object.entries(PALETTES).map(([k, v]) => [k, v.name])) },
  { key: "mode", label: "Mode", options: MODES },
  { key: "type", label: "Type", options: Object.fromEntries(Object.entries(TYPES).map(([k, v]) => [k, v.name])) },
  { key: "controls", label: "Filters", options: Object.fromEntries(Object.entries(CONTROLS).map(([k, v]) => [k, v.name])) },
  { key: "frame", label: "Plate frame", options: FRAMES },
  { key: "corners", label: "Corners", options: CORNERS },
  { key: "density", label: "Grid", options: DENSITY },
];

type Axis = "color" | "origin" | "district";

const AXES: { axis: Axis; label: string; all: string; get: (s: BundleSpecimen) => string | null | undefined }[] = [
  { axis: "color", label: "Color", all: "every color", get: (s) => s.taxonomy.bagColor },
  { axis: "origin", label: "Bag origin", all: "any store", get: (s) => s.taxonomy.bagOrigin },
  { axis: "district", label: "District", all: "all of Amsterdam", get: (s) => s.location.stadsdeelName },
];

function useSystemDark(): boolean {
  const [dark, setDark] = useState(false);
  useEffect(() => {
    const mq = window.matchMedia("(prefers-color-scheme: dark)");
    setDark(mq.matches);
    const onChange = (e: MediaQueryListEvent) => setDark(e.matches);
    mq.addEventListener("change", onChange);
    return () => mq.removeEventListener("change", onChange);
  }, []);
  return dark;
}

export function StyleStudy({
  taxonomy,
  mediaBaseUrl,
}: {
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
}) {
  const { bundle } = useLiveArchive();
  const specimens = bundle.specimens;
  const [choice, setChoice] = useState<Choice>(DEFAULT_CHOICE);
  const [filters, setFilters] = useState<Record<Axis, string>>({ color: "", origin: "", district: "" });
  const [openChip, setOpenChip] = useState<Axis | null>(null);
  const [expanded, setExpanded] = useState<Record<Axis, boolean>>({ color: false, origin: false, district: false });
  const systemDark = useSystemDark();

  useEffect(() => {
    const params = new URLSearchParams(window.location.search);
    setChoice((prev) => {
      const next = { ...prev };
      for (const group of GROUPS) {
        const value = params.get(group.key);
        if (value && value in group.options) next[group.key] = value;
      }
      return next;
    });
  }, []);

  const query = useMemo(
    () =>
      GROUPS.map((g) => `${g.key}=${choice[g.key]}`).join("&"),
    [choice]
  );

  useEffect(() => {
    window.history.replaceState(null, "", `/style?${query}`);
  }, [query]);

  const dark = choice.mode === "dark" || (choice.mode === "system" && systemDark);
  const tokens = PALETTES[choice.palette][dark ? "dark" : "light"];
  const type = TYPES[choice.type];

  // Apply the study tokens to the whole page, header and footer included.
  useEffect(() => {
    const root = document.documentElement.style;
    const vars: Record<string, string> = {
      "--bg-paper": tokens.paper,
      "--bg-surface": tokens.surface,
      "--ink-primary": tokens.ink,
      "--ink-muted": tokens.muted,
      "--line-hairline": tokens.line,
      "--accent": tokens.accent,
      "--font-display": type.display,
      "--font-body": type.body,
      "--font-mono": type.mono,
    };
    for (const [k, v] of Object.entries(vars)) root.setProperty(k, v);
    root.setProperty("color-scheme", dark ? "dark" : "light");
    return () => {
      for (const k of Object.keys(vars)) root.removeProperty(k);
      root.removeProperty("color-scheme");
    };
  }, [tokens, type, dark]);

  const filtered = useMemo(
    () =>
      specimens.filter((s) =>
        AXES.every(({ axis, get }) => !filters[axis] || get(s) === filters[axis])
      ),
    [specimens, filters]
  );

  const facets = useMemo(() => {
    const out = {} as Record<Axis, { value: string; label: string; count: number; hex: string | null }[]>;
    for (const { axis, get } of AXES) {
      const pool = specimens.filter((s) =>
        AXES.every((o) => o.axis === axis || !filters[o.axis] || o.get(s) === filters[o.axis])
      );
      const counts = new Map<string, { count: number; hex: string | null }>();
      for (const s of pool) {
        const v = get(s);
        if (!v) continue;
        const entry = counts.get(v) || { count: 0, hex: null };
        entry.count += 1;
        const hex = s.ml?.dominantColorHex;
        if (!entry.hex && hex && /^#[0-9a-fA-F]{6}$/.test(hex)) entry.hex = hex;
        counts.set(v, entry);
      }
      out[axis] = Array.from(counts.entries())
        .map(([value, e]) => ({
          value,
          label:
            axis === "color"
              ? labelFor(value, taxonomy.bagColor)
              : axis === "origin"
                ? labelFor(value, taxonomy.bagOrigin)
                : value,
          count: e.count,
          hex: e.hex,
        }))
        .sort((a, b) => b.count - a.count || a.label.localeCompare(b.label));
    }
    return out;
  }, [specimens, filters, taxonomy]);

  const setFilter = (axis: Axis, value: string) =>
    setFilters((prev) => ({ ...prev, [axis]: value }));
  const anyFilter = AXES.some(({ axis }) => filters[axis]);
  const sample = filtered[0];

  const radius = `${choice.corners}px`;
  const gridCols =
    choice.density === "3"
      ? "grid-cols-2 sm:grid-cols-3"
      : choice.density === "6"
        ? "grid-cols-3 sm:grid-cols-4 lg:grid-cols-6"
        : "grid-cols-2 sm:grid-cols-3 md:grid-cols-4";

  return (
    <div className="space-y-10">
      <link rel="stylesheet" href={STUDY_FONTS} />

      <section
        aria-label="Study options"
        className="sticky top-0 z-10 -mx-5 space-y-3 border-b border-[var(--line-hairline)] bg-[var(--bg-paper)] px-5 py-4"
      >
        <div className="grid gap-x-8 gap-y-3 md:grid-cols-2">
          {GROUPS.map((group) => (
            <div key={group.key} className="flex flex-wrap items-baseline gap-x-4 gap-y-1">
              <span className="meta-label w-24 shrink-0">{group.label}</span>
              {Object.entries(group.options).map(([value, label]) => (
                <button
                  key={value}
                  type="button"
                  aria-pressed={choice[group.key] === value}
                  onClick={() => setChoice((prev) => ({ ...prev, [group.key]: value }))}
                  className="choice"
                >
                  {label}
                </button>
              ))}
            </div>
          ))}
        </div>
        <p className="mono-meta text-xs text-[var(--ink-muted)]">
          {PALETTES[choice.palette].note} {TYPES[choice.type].note} {CONTROLS[choice.controls].note}
        </p>
        <p className="mono-meta text-xs text-[var(--ink-primary)]">{query}</p>
      </section>

      <section className="space-y-3 border-b border-[var(--line-hairline)] pb-6">
        <h1
          className="text-2xl sm:text-3xl"
          style={{
            fontWeight: type.titleWeight,
            letterSpacing: type.titleTracking,
            fontSize: `calc(${type.titleScale} * clamp(1.5rem, 3vw, 1.875rem))`,
            lineHeight: 1.1,
          }}
        >
          {siteCopy.home.heading}
        </h1>
        <p className="max-w-2xl text-sm leading-relaxed text-[var(--ink-muted)]">
          {siteCopy.home.intro}
        </p>
      </section>

      <section className="space-y-4 border-b border-[var(--line-hairline)] pb-5">
        {choice.controls === "index" && (
          <div className="grid grid-cols-2 gap-x-6 gap-y-4 sm:grid-cols-3 lg:grid-cols-6">
            {AXES.map(({ axis, label }) => (
              <IndexSelect
                key={axis}
                label={label}
                value={filters[axis]}
                onChange={(v) => setFilter(axis, v)}
                options={facets[axis]}
                emptyLabel="All"
                emptyCount={filtered.length}
              />
            ))}
          </div>
        )}

        {choice.controls === "sentence" && (
          <p className="text-xl leading-relaxed sm:text-2xl" style={{ fontFamily: "var(--font-display, inherit)" }}>
            Showing {sentenceSelect("color")}
            {" bags from "}
            {sentenceSelect("origin")}
            {" in "}
            {sentenceSelect("district")}.
          </p>
        )}

        {choice.controls === "open" && (
          <div className="grid gap-8 sm:grid-cols-3">
            {AXES.map(({ axis, label }) => (
              <div key={axis}>{openIndexColumn(axis, label)}</div>
            ))}
          </div>
        )}

        {choice.controls === "chips" && chipFilters()}

        <div className="flex items-center justify-between gap-3">
          <span className="mono-meta text-xs text-[var(--ink-muted)]">
            {filtered.length === specimens.length
              ? `${specimens.length} plates`
              : `${filtered.length} of ${specimens.length} plates`}
          </span>
          {anyFilter && (
            <button
              type="button"
              className="text-action"
              onClick={() => setFilters({ color: "", origin: "", district: "" })}
            >
              Clear filters
            </button>
          )}
        </div>
      </section>

      <section className={`grid gap-x-5 gap-y-8 ${gridCols}`}>
        {filtered.slice(0, Number(choice.density) * 2).map((s) => {
          const hex = s.ml?.dominantColorHex && /^#[0-9a-fA-F]{6}$/.test(s.ml.dominantColorHex) ? s.ml.dominantColorHex : null;
          return (
            <figure key={s.id} className="space-y-2.5">
              <div
                className="overflow-hidden"
                style={{
                  borderRadius: radius,
                  border: choice.frame === "hairline" ? "1px solid var(--line-hairline)" : "none",
                  background: choice.frame === "mat" ? "var(--bg-surface)" : "transparent",
                  padding: choice.frame === "mat" ? "10%" : 0,
                  boxShadow: choice.frame === "mat" ? "inset 0 0 0 1px var(--line-hairline)" : "none",
                }}
              >
                <img
                  src={mediaUrlFor(s.images.w800, mediaBaseUrl)}
                  alt={formatSpecimenAlt(s, taxonomy)}
                  loading="lazy"
                  className="aspect-[4/5] w-full object-cover"
                  style={{ borderRadius: choice.frame === "mat" ? 0 : undefined }}
                />
              </div>
              <figcaption className="space-y-0.5 text-xs">
                <div className="flex items-baseline justify-between gap-2">
                  <span className="truncate font-medium">{formatNeighborhood(s)}</span>
                  <span className="mono-meta shrink-0 text-[11px] text-[var(--ink-muted)]">
                    {s.capturedAt.slice(0, 10)}
                  </span>
                </div>
                <p className="flex items-center gap-1.5 truncate text-[var(--ink-muted)]">
                  {hex && (
                    <span aria-hidden="true" className="inline-block h-[7px] w-[7px] shrink-0 rounded-full" style={{ backgroundColor: hex }} />
                  )}
                  {[
                    s.taxonomy.bagOrigin ? labelFor(s.taxonomy.bagOrigin, taxonomy.bagOrigin) : null,
                    s.taxonomy.bagColor ? labelFor(s.taxonomy.bagColor, taxonomy.bagColor) : null,
                  ]
                    .filter(Boolean)
                    .join(" · ")}
                </p>
              </figcaption>
            </figure>
          );
        })}
      </section>

      <section className="grid gap-10 border-t border-[var(--line-hairline)] pt-8 md:grid-cols-2">
        <div className="space-y-4">
          <h2 className="section-title">Plate details</h2>
          {sample && (
            <dl className="divide-y divide-[var(--line-hairline)] border-y border-[var(--line-hairline)] text-sm">
              {[
                ["Neighborhood", formatNeighborhood(sample)],
                ["Bag origin", labelFor(sample.taxonomy.bagOrigin, taxonomy.bagOrigin)],
                ["Bag color", labelFor(sample.taxonomy.bagColor, taxonomy.bagColor)],
                ["Brand", labelFor(sample.taxonomy.bikeBrand, taxonomy.bikeBrand)],
                ["Captured", sample.capturedAt.slice(0, 10)],
              ].map(([k, v]) => (
                <div key={k} className="flex items-baseline justify-between gap-4 py-2">
                  <dt className="text-[var(--ink-muted)]">{k}</dt>
                  <dd className="mono-meta text-right">{v}</dd>
                </div>
              ))}
            </dl>
          )}
          <div className="flex items-center justify-between">
            <button type="button" className="action">Previous</button>
            <button type="button" className="action">Next</button>
          </div>
        </div>

        <div className="space-y-4">
          <h2 className="section-title">Map controls</h2>
          <div className="flex flex-wrap items-baseline gap-x-4 gap-y-1.5">
            <button type="button" aria-pressed="true" className="choice">
              All <span className="choice-count">{specimens.length}</span>
            </button>
            {facets.district.slice(0, 4).map((d) => (
              <button key={d.value} type="button" aria-pressed="false" className="choice">
                {d.label} <span className="choice-count">{d.count}</span>
              </button>
            ))}
          </div>
          <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
            <button type="button" className="action">Fit sightings</button>
            <button type="button" aria-pressed="true" className="toggle">Bag colors</button>
            <button type="button" aria-pressed="false" className="toggle">Neighborhoods</button>
            <button type="button" className="text-action">Clear selection</button>
          </div>

          <h2 className="section-title pt-4">Tokens</h2>
          <div className="grid grid-cols-3 gap-3">
            {(Object.entries(tokens) as [string, string][]).map(([name, hex]) => (
              <div key={name} className="space-y-1">
                <div className="h-10 border border-[var(--line-hairline)]" style={{ backgroundColor: hex, borderRadius: radius }} />
                <p className="mono-meta text-[11px] text-[var(--ink-muted)]">
                  {name} {hex}
                </p>
              </div>
            ))}
          </div>
        </div>
      </section>
    </div>
  );

  function sentenceSelect(axis: Axis) {
    const def = AXES.find((a) => a.axis === axis)!;
    return (
      <span className="relative inline-block">
        <select
          aria-label={def.label}
          value={filters[axis]}
          onChange={(e) => setFilter(axis, e.target.value)}
          className="cursor-pointer appearance-none border-0 border-b-2 bg-transparent p-0 pr-1 focus-visible:outline-2"
          style={{
            font: "inherit",
            color: filters[axis] ? "var(--accent)" : "var(--ink-primary)",
            borderColor: filters[axis] ? "var(--accent)" : "var(--line-hairline)",
            borderRadius: 0,
          }}
        >
          <option value="">{def.all}</option>
          {facets[axis].map((o) => (
            <option key={o.value} value={o.value}>
              {o.label} ({o.count})
            </option>
          ))}
        </select>
      </span>
    );
  }

  function openIndexColumn(axis: Axis, label: string) {
    const options = facets[axis];
    const shown = expanded[axis] ? options : options.slice(0, 6);
    return (
      <div className="space-y-2">
        <p className="meta-label">{label}</p>
        <ul className="text-sm">
          {shown.map((o) => {
            const active = filters[axis] === o.value;
            return (
              <li key={o.value}>
                <button
                  type="button"
                  aria-pressed={active}
                  onClick={() => setFilter(axis, active ? "" : o.value)}
                  className="flex w-full items-baseline justify-between gap-3 border-b border-[var(--line-hairline)] py-1 text-left"
                  style={{ color: active ? "var(--accent)" : filters[axis] ? "var(--ink-muted)" : "var(--ink-primary)" }}
                >
                  <span className="flex items-center gap-2 truncate">
                    {axis === "color" && o.hex && (
                      <span aria-hidden="true" className="inline-block h-2 w-2 rounded-full" style={{ backgroundColor: o.hex }} />
                    )}
                    {o.label}
                  </span>
                  <span className="choice-count">{o.count}</span>
                </button>
              </li>
            );
          })}
        </ul>
        {options.length > 6 && (
          <button type="button" className="text-action" onClick={() => setExpanded((prev) => ({ ...prev, [axis]: !prev[axis] }))}>
            {expanded[axis] ? "Fewer" : `${options.length - 6} more`}
          </button>
        )}
      </div>
    );
  }

  function chipFilters() {
    const open = openChip;
    const setOpen = setOpenChip;
    return (
      <div className="flex flex-wrap gap-2">
        {AXES.map(({ axis, label }) => {
          const active = Boolean(filters[axis]);
          const current = facets[axis].find((o) => o.value === filters[axis]);
          return (
            <div key={axis} className="relative">
              <button
                type="button"
                aria-expanded={open === axis}
                onClick={() => setOpen(open === axis ? null : axis)}
                className="action"
                style={{
                  borderRadius: radius,
                  borderColor: active ? "var(--accent)" : undefined,
                  color: active ? "var(--accent)" : undefined,
                }}
              >
                {label}
                {current ? `: ${current.label}` : ""}
                <svg aria-hidden="true" viewBox="0 0 9 6" width="9" height="6" fill="none" stroke="currentColor" strokeWidth="1.2">
                  <path d="M0.5 0.75 4.5 4.75 8.5 0.75" />
                </svg>
              </button>
              {open === axis && (
                <div
                  className="absolute left-0 top-full z-20 mt-1 max-h-72 w-60 overflow-auto border border-[var(--line-hairline)] bg-[var(--bg-surface)] py-1 text-sm"
                  style={{ borderRadius: radius }}
                >
                  {[{ value: "", label: "All", count: filtered.length, hex: null }, ...facets[axis]].map((o) => (
                    <button
                      key={o.value || "all"}
                      type="button"
                      onClick={() => {
                        setFilter(axis, o.value);
                        setOpen(null);
                      }}
                      className="flex w-full items-center justify-between gap-3 px-3 py-1.5 text-left hover:bg-[var(--bg-paper)]"
                      style={{ color: filters[axis] === o.value ? "var(--accent)" : undefined }}
                    >
                      <span className="flex items-center gap-2 truncate">
                        {axis === "color" && (
                          <span
                            aria-hidden="true"
                            className="inline-block h-3 w-3 rounded-full border border-[var(--line-hairline)]"
                            style={{ backgroundColor: o.hex ?? "transparent" }}
                          />
                        )}
                        {o.label}
                      </span>
                      <span className="choice-count">{o.count}</span>
                    </button>
                  ))}
                </div>
              )}
            </div>
          );
        })}
      </div>
    );
  }
}
