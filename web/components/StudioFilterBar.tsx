"use client";

import { IndexSelect } from "@/components/ui/IndexSelect";
import { TIME_OF_DAY_OPTIONS, labelFor } from "@/lib/format";
import type { BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";
import type {
  StudioFilterState,
  StudioSortMode,
  StudioWeatherFilter,
} from "@/lib/studio-filter";

interface StudioFilterBarProps {
  taxonomy: TaxonomyCatalog;
  specimens: BundleSpecimen[];
  matchedCount: number;
  filter: StudioFilterState;
  onChange: (next: StudioFilterState) => void;
}

export function StudioFilterBar({
  taxonomy,
  specimens,
  matchedCount,
  filter,
  onChange,
}: StudioFilterBarProps) {
  const originCounts = new Map<string, number>();
  const colorCounts = new Map<string, number>();
  const brandCounts = new Map<string, number>();
  for (const s of specimens) {
    const o = s.taxonomy.bagOrigin || "__unlabeled__";
    originCounts.set(o, (originCounts.get(o) || 0) + 1);
    if (s.taxonomy.bagColor) {
      colorCounts.set(s.taxonomy.bagColor, (colorCounts.get(s.taxonomy.bagColor) || 0) + 1);
    }
    if (s.taxonomy.bikeBrand) {
      brandCounts.set(s.taxonomy.bikeBrand, (brandCounts.get(s.taxonomy.bikeBrand) || 0) + 1);
    }
  }

  const originOptions = [
    { value: "", label: `All bags (${specimens.length})` },
    ...[...originCounts.entries()]
      .sort((a, b) => b[1] - a[1])
      .map(([id, count]) => ({
        value: id,
        label:
          id === "__unlabeled__"
            ? `Unlabeled (${count})`
            : `${labelFor(id, taxonomy.bagOrigin)} (${count})`,
      })),
  ];

  const colorOptions = [
    { value: "", label: "All colours" },
    ...[...colorCounts.entries()]
      .sort((a, b) => b[1] - a[1])
      .map(([id, count]) => ({
        value: id,
        label: `${labelFor(id, taxonomy.bagColor)} (${count})`,
      })),
  ];

  const brandOptions = [
    { value: "", label: "All bikes" },
    ...[...brandCounts.entries()]
      .sort((a, b) => b[1] - a[1])
      .map(([id, count]) => ({
        value: id,
        label: `${labelFor(id, taxonomy.bikeBrand)} (${count})`,
      })),
  ];

  const facingOptions = [
    { value: "", label: "Any facing" },
    { value: "left", label: "Facing left ←" },
    { value: "right", label: "Facing right →" },
  ];

  const timeOptions = [
    { value: "", label: "Any time" },
    ...TIME_OF_DAY_OPTIONS.map((t) => ({ value: t.id, label: t.label })),
  ];

  const weatherOptions: Array<{ value: StudioWeatherFilter; label: string }> = [
    { value: "", label: "Any weather" },
    { value: "dry", label: "Dry days (< 0.2 mm)" },
    { value: "rainy", label: "Rainy days" },
  ];

  const sortOptions: Array<{ value: StudioSortMode; label: string }> = [
    { value: "strongest", label: "Strongest first" },
    { value: "newest", label: "Newest first" },
    { value: "color", label: "Colour spectrum" },
    { value: "shuffle", label: "Shuffled" },
  ];

  const update = (patch: Partial<StudioFilterState>) =>
    onChange({ ...filter, ...patch });

  return (
    <div className="no-print space-y-2.5 border border-[var(--line-hairline)] bg-[var(--bg-paper)] p-3">
      <div className="flex flex-wrap items-center gap-2">
        <IndexSelect
          label="Bag origin"
          value={filter.bagOrigin}
          onChange={(v) => update({ bagOrigin: v })}
          options={originOptions}
        />
        <IndexSelect
          label="Bag colour"
          value={filter.bagColor}
          onChange={(v) => update({ bagColor: v })}
          options={colorOptions}
        />
        <IndexSelect
          label="Bike brand"
          value={filter.bikeBrand}
          onChange={(v) => update({ bikeBrand: v })}
          options={brandOptions}
        />
        <IndexSelect
          label="Facing"
          value={filter.saddleFacing}
          onChange={(v) => update({ saddleFacing: v })}
          options={facingOptions}
        />
        <IndexSelect
          label="Time of day"
          value={filter.timeOfDay}
          onChange={(v) => update({ timeOfDay: v })}
          options={timeOptions}
        />
        <IndexSelect
          label="Weather"
          value={filter.weather}
          onChange={(v) => update({ weather: v as StudioWeatherFilter })}
          options={weatherOptions}
        />
        <IndexSelect
          label="Order"
          value={filter.sort}
          onChange={(v) => update({ sort: v as StudioSortMode })}
          options={sortOptions}
        />
      </div>

      <div className="flex flex-wrap items-center justify-between gap-2 pt-1">
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            className="toggle"
            aria-pressed={filter.highResOnly}
            onClick={() => update({ highResOnly: !filter.highResOnly })}
          >
            High-res only
          </button>
          <button
            type="button"
            className="toggle"
            aria-pressed={filter.bikeState === "mounted"}
            onClick={() =>
              update({
                bikeState: filter.bikeState === "mounted" ? "" : "mounted",
              })
            }
          >
            Mounted riders only
          </button>
          <button
            type="button"
            className="choice"
            onClick={() => update({ sort: "shuffle", seed: filter.seed + 1 })}
          >
            Shuffle
          </button>
        </div>

        <span className="mono-meta text-xs text-[var(--ink-muted)]">
          {matchedCount} matching plates
        </span>
      </div>
    </div>
  );
}
