"use client";

import { AboutMLShowcase } from "@/components/AboutMLShowcase";
import { AboutWeatherViz } from "@/components/AboutWeatherViz";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import { buildFacetPath } from "@/lib/facet-path";
import { type CountEntry, computeArchiveStats } from "@/lib/format";
import { type Locale, getUiCopy, localizePath } from "@/lib/i18n";
import type { TaxonomyCatalog } from "@/lib/schema";

function BreakdownCard({
  title,
  entries,
  filterParam,
  locale,
  emptyLabel,
}: {
  title: string;
  entries: CountEntry[];
  filterParam?: "origin" | "brand" | "color" | "camera";
  locale: Locale;
  emptyLabel: string;
}) {
  const maxCount = entries.length > 0 ? Math.max(...entries.map((e) => e.count), 1) : 1;

  return (
    <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
      <h2 className="text-sm font-semibold">{title}</h2>
      {entries.length === 0 ? (
        <p className="mt-3 text-xs text-[var(--ink-muted)]">{emptyLabel}</p>
      ) : (
        <dl className="mt-3 space-y-2.5 text-xs">
          {entries.slice(0, 12).map((entry) => {
            const pct = Math.max(Math.round((entry.count / maxCount) * 100), 3);
            const rowInner = (
              <>
                <div className="flex items-center justify-between">
                  <dt className="truncate">{entry.label}</dt>
                  <dd className="mono-meta text-[var(--ink-muted)]">
                    {entry.count}
                  </dd>
                </div>
                <div className="h-1.5 w-full overflow-hidden rounded-full bg-[var(--bg-paper)]">
                  <div
                    className="h-full rounded-full bg-[var(--ink-primary)] opacity-60"
                    style={{ width: `${pct}%` }}
                  />
                </div>
              </>
            );
            return filterParam ? (
              <a
                key={entry.key}
                href={localizePath(
                  buildFacetPath({ [filterParam]: entry.key }),
                  locale
                )}
                className="-mx-1 block space-y-1 rounded px-1 py-0.5 transition-colors hover:bg-[var(--bg-paper)]"
              >
                {rowInner}
              </a>
            ) : (
              <div key={entry.key} className="space-y-1">
                {rowInner}
              </div>
            );
          })}
        </dl>
      )}
    </div>
  );
}

export function AboutStatsClient({
  taxonomy,
  mediaBaseUrl,
  locale = "en",
}: {
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
  locale?: Locale;
}) {
  const { bundle } = useLiveArchive();
  const ui = getUiCopy(locale);
  const stats = computeArchiveStats(bundle.specimens, taxonomy, locale);

  return (
    <div className="space-y-10">
      <AboutMLShowcase
        taxonomy={taxonomy}
        mediaBaseUrl={mediaBaseUrl}
        locale={locale}
      />

      <section className="space-y-4">
        <h2 className="section-title">
          {ui.about.geographicReach}
        </h2>
        <div className="grid gap-4 sm:grid-cols-3">
          <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
            <p className="text-xs text-[var(--ink-muted)]">{ui.about.plates}</p>
            <p className="mono-meta mt-1 text-2xl font-semibold">
              {stats.totalSpecimens}
            </p>
          </div>
          <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
            <p className="text-xs text-[var(--ink-muted)]">
              {ui.about.neighborhoods}
            </p>
            <p className="mono-meta mt-1 text-2xl font-semibold">
              {stats.buurtCount}
            </p>
          </div>
          <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
            <p className="text-xs text-[var(--ink-muted)]">
              {ui.about.districts}
            </p>
            <p className="mono-meta mt-1 text-2xl font-semibold">
              {stats.wijkCount}
            </p>
          </div>
        </div>
      </section>

      <AboutWeatherViz locale={locale} />

      <section className="grid gap-4 md:grid-cols-2">
        <BreakdownCard
          title={ui.about.breakdowns.bagOrigins}
          entries={stats.byBagOrigin}
          filterParam="origin"
          locale={locale}
          emptyLabel={ui.about.noEntries}
        />
        <BreakdownCard
          title={ui.about.breakdowns.bikeBrands}
          entries={stats.byBikeBrand}
          filterParam="brand"
          locale={locale}
          emptyLabel={ui.about.noEntries}
        />
        <BreakdownCard
          title={ui.about.breakdowns.bagColors}
          entries={stats.byBagColor}
          filterParam="color"
          locale={locale}
          emptyLabel={ui.about.noEntries}
        />
        <BreakdownCard
          title={ui.about.breakdowns.districts}
          entries={stats.byWijk}
          locale={locale}
          emptyLabel={ui.about.noEntries}
        />
        <BreakdownCard
          title={ui.about.breakdowns.cameras}
          entries={stats.byCameraProfile}
          filterParam="camera"
          locale={locale}
          emptyLabel={ui.about.noEntries}
        />
      </section>
    </div>
  );
}
