"use client";

import { useLiveArchive } from "@/components/LiveArchiveProvider";
import { type CountEntry, computeArchiveStats } from "@/lib/format";
import type { TaxonomyCatalog } from "@/lib/schema";

function BreakdownCard({
  title,
  entries,
}: {
  title: string;
  entries: CountEntry[];
}) {
  return (
    <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
      <h2 className="text-sm font-semibold">{title}</h2>
      {entries.length === 0 ? (
        <p className="mt-3 text-xs text-[var(--ink-muted)]">No entries yet.</p>
      ) : (
        <dl className="mt-3 divide-y divide-[var(--line-hairline)] text-xs">
          {entries.slice(0, 12).map((entry) => (
            <div
              key={entry.key}
              className="flex items-center justify-between py-1.5"
            >
              <dt>{entry.label}</dt>
              <dd className="mono-meta text-[var(--ink-muted)]">
                {entry.count}
              </dd>
            </div>
          ))}
        </dl>
      )}
    </div>
  );
}

export function AboutStatsClient({ taxonomy }: { taxonomy: TaxonomyCatalog }) {
  const { bundle } = useLiveArchive();
  const stats = computeArchiveStats(bundle.specimens, taxonomy);

  return (
    <div className="space-y-10">
      <section className="space-y-4">
        <h2 className="text-sm font-semibold uppercase tracking-wider text-[var(--ink-muted)]">
          Totals
        </h2>
        <div className="grid gap-4 sm:grid-cols-3">
          <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
            <p className="text-xs text-[var(--ink-muted)]">Plates</p>
            <p className="mono-meta mt-1 text-2xl font-semibold">
              {stats.totalSpecimens}
            </p>
          </div>
          <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
            <p className="text-xs text-[var(--ink-muted)]">Neighborhoods</p>
            <p className="mono-meta mt-1 text-2xl font-semibold">
              {stats.buurtCount}
            </p>
          </div>
          <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
            <p className="text-xs text-[var(--ink-muted)]">Districts</p>
            <p className="mono-meta mt-1 text-2xl font-semibold">
              {stats.wijkCount}
            </p>
          </div>
        </div>
      </section>

      <section className="grid gap-4 md:grid-cols-2">
        <BreakdownCard title="Bag origins" entries={stats.byBagOrigin} />
        <BreakdownCard title="Bike brands" entries={stats.byBikeBrand} />
        <BreakdownCard title="Districts" entries={stats.byWijk} />
        <BreakdownCard title="Cameras" entries={stats.byCameraProfile} />
      </section>
    </div>
  );
}
