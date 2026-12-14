"use client";

import { useMemo, useState } from "react";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import {
  SADDLE_FACING_FALLBACK_OPTIONS,
  TIME_OF_DAY_OPTIONS,
  formatNeighborhood,
  formatTagWithSource,
  labelFor,
  mediaUrlFor,
  publicSpecimenKey,
  timeOfDayFor,
} from "@/lib/format";
import { type Locale, getUiCopy, localizePath } from "@/lib/i18n";
import type { BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";

interface AboutMLShowcaseProps {
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
  locale?: Locale;
}

function hexSortKey(hex: string | null | undefined): number {
  if (!hex || !/^#[0-9a-fA-F]{6}$/.test(hex)) return 999;
  const r = parseInt(hex.slice(1, 3), 16) / 255;
  const g = parseInt(hex.slice(3, 5), 16) / 255;
  const b = parseInt(hex.slice(5, 7), 16) / 255;
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const delta = max - min;
  const sat = max > 0 ? delta / max : 0;
  if (sat < 0.16) {
    return 100 + max;
  }
  let hue = 0;
  if (max === r) hue = ((g - b) / delta) % 6;
  else if (max === g) hue = (b - r) / delta + 2;
  else hue = (r - g) / delta + 4;
  hue /= 6;
  if (hue < 0) hue += 1;
  return hue;
}

export function AboutMLShowcase({
  taxonomy,
  mediaBaseUrl,
  locale = "en",
}: AboutMLShowcaseProps) {
  const ui = getUiCopy(locale).about.ml;
  const { bundle } = useLiveArchive();
  const specimens = bundle.specimens;
  const mlSummary = bundle.mlSummary;

  const [clusterMode, setClusterMode] = useState<"clusters" | "colors">("clusters");
  const [selectedId, setSelectedId] = useState<string | null>(null);

  const specimenById = useMemo(() => {
    const map = new Map<string, BundleSpecimen>();
    for (const s of specimens) {
      map.set(s.id, s);
    }
    return map;
  }, [specimens]);

  const metrics = useMemo(() => {
    const scannedCount =
      mlSummary?.scannedCount ?? specimens.filter((s) => Boolean(s.ml)).length;
    const handCount =
      mlSummary?.handLabeledBagOriginCount ??
      specimens.filter(
        (s) => s.taxonomy.bagOrigin && s.ml?.bagOriginSource === "human"
      ).length;
    const modelOriginCount =
      mlSummary?.modelClassifiedBagOriginCount ??
      specimens.filter((s) => s.ml?.bagOriginSource === "model").length;
    const modelColorCount =
      mlSummary?.modelClassifiedBagColorCount ??
      specimens.filter((s) => s.ml?.bagColorSource === "model").length;
    const distinctBrands =
      mlSummary?.distinctBagBrandsTrained ??
      new Set(
        specimens
          .filter((s) => s.taxonomy.bagOrigin && s.ml?.bagOriginSource === "human")
          .map((s) => s.taxonomy.bagOrigin)
      ).size;

    return {
      scannedCount,
      handCount,
      modelOriginCount,
      modelColorCount,
      distinctBrands,
      evalCount: mlSummary?.leaveOneOutEvaluatedCount ?? 0,
      evalCorrect: mlSummary?.leaveOneOutCorrectCount ?? 0,
      evalAccuracy: mlSummary?.leaveOneOutAccuracy ?? null,
    };
  }, [mlSummary, specimens]);

  const exemplar = useMemo(() => {
    if (mlSummary?.exemplarSpecimenId) {
      const exact = specimenById.get(mlSummary.exemplarSpecimenId);
      if (exact) return exact;
    }
    return (
      specimens.find(
        (s) => s.ml?.bagOriginSource === "model" && s.taxonomy.bagOrigin
      ) ||
      specimens.find((s) => Boolean(s.ml)) ||
      specimens[0] ||
      null
    );
  }, [mlSummary, specimenById, specimens]);

  const exemplarNeighbors = useMemo(() => {
    if (!mlSummary?.exemplarNeighbors) return [];
    return mlSummary.exemplarNeighbors
      .map((n) => {
        const match = specimenById.get(n.specimenId);
        return match ? { neighbor: n, specimen: match } : null;
      })
      .filter(
        (item): item is { neighbor: (typeof mlSummary.exemplarNeighbors)[number]; specimen: BundleSpecimen } =>
          item !== null
      );
  }, [mlSummary, specimenById]);

  const embeddedPoints = useMemo(() => {
    return specimens.filter(
      (s) =>
        typeof s.ml?.embeddingX === "number" &&
        typeof s.ml?.embeddingY === "number"
    );
  }, [specimens]);

  const activePoint = useMemo(() => {
    if (selectedId) {
      const match = specimenById.get(selectedId);
      if (match) return match;
    }
    return exemplar || embeddedPoints[0] || specimens[0] || null;
  }, [selectedId, specimenById, exemplar, embeddedPoints, specimens]);

  const spectrumSpecimens = useMemo(() => {
    return [...specimens]
      .sort((a, b) => hexSortKey(a.ml?.dominantColorHex) - hexSortKey(b.ml?.dominantColorHex))
      .slice(0, 72);
  }, [specimens]);

  return (
    <div className="space-y-10">
      <section className="space-y-4">
        <h2 className="section-title">
          {ui.scorecardTitle}
        </h2>
        <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
          <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
            <p className="text-xs text-[var(--ink-muted)]">{ui.electricBikes}</p>
            <p className="mono-meta mt-1 text-2xl font-semibold">
              {specimens.length}
            </p>
            <p className="mt-1 text-xs text-[var(--ink-muted)]">
              {ui.scannedByVision(metrics.scannedCount)}
            </p>
          </div>

          <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
            <p className="text-xs text-[var(--ink-muted)]">{ui.trainedByHand}</p>
            <p className="mono-meta mt-1 text-2xl font-semibold">
              {metrics.handCount}
            </p>
            <p className="mt-1 text-xs text-[var(--ink-muted)]">
              {ui.acrossStoreBrands(metrics.distinctBrands)}
            </p>
          </div>

          <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
            <p className="text-xs text-[var(--ink-muted)]">{ui.autoClassified}</p>
            <p className="mono-meta mt-1 text-2xl font-semibold">
              {metrics.modelOriginCount}
            </p>
            <p className="mt-1 text-xs text-[var(--ink-muted)]">
              {ui.colorsInferred(metrics.modelColorCount)}
            </p>
          </div>

          <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
            <p className="text-xs text-[var(--ink-muted)]">{ui.measuredAccuracy}</p>
            <p className="mono-meta mt-1 text-2xl font-semibold">
              {metrics.evalAccuracy !== null
                ? `${Math.round(metrics.evalAccuracy * 100)}%`
                : ui.growingSet}
            </p>
            <p className="mt-1 text-xs text-[var(--ink-muted)]">
              {metrics.evalAccuracy !== null
                ? ui.leaveOneOut(metrics.evalCorrect, metrics.evalCount)
                : ui.needsTwoPerStore}
            </p>
          </div>
        </div>
      </section>

      <section className="space-y-4">
        <h2 className="section-title">{ui.howMeasuredTitle}</h2>
        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-5">
          {ui.steps.map((item) => (
            <div
              key={item.step}
              className="flex flex-col justify-between gap-2 rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-3.5"
            >
              <div className="space-y-1">
                <p className="mono-meta text-[10px] tracking-widest text-[var(--ink-muted)]">
                  {item.step} · {item.signal}
                </p>
                <p className="text-sm font-medium text-[var(--ink-primary)]">
                  {item.name}
                </p>
              </div>
              <p className="text-xs leading-relaxed text-[var(--ink-muted)]">
                {item.detail}
              </p>
            </div>
          ))}
        </div>
      </section>

      {exemplar && (
        <section className="space-y-4">
          <div className="flex flex-wrap items-baseline justify-between gap-2">
            <h2 className="section-title">
              {ui.howModelReadsTitle}
            </h2>
            <p className="text-xs text-[var(--ink-muted)]">
              {ui.liveTracePrefix}
              {mlSummary?.modelName || ui.defaultModelName}.
            </p>
          </div>

          <div className="grid gap-4 md:grid-cols-2 lg:grid-cols-4">
            <div className="flex flex-col justify-between rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
              <div className="space-y-3">
                <p className="meta-label">
                  {ui.step1}
                </p>
                <a
                  href={localizePath(`/specimen/${publicSpecimenKey(exemplar)}`, locale)}
                  className="block overflow-hidden rounded-sm border border-[var(--line-hairline)]"
                >
                  <img
                    src={mediaUrlFor(exemplar.images.w800, mediaBaseUrl)}
                    alt={formatNeighborhood(exemplar, locale)}
                    className="aspect-[4/5] w-full object-cover"
                  />
                </a>
              </div>
              <div className="mt-3 text-xs">
                <p className="font-medium text-[var(--ink-primary)]">
                  {formatNeighborhood(exemplar, locale)}
                </p>
                <p className="mono-meta text-[11px] text-[var(--ink-muted)]">
                  {exemplar.capturedAt.slice(0, 10)}
                </p>
              </div>
            </div>

            <div className="flex flex-col justify-between rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
              <div className="space-y-3">
                <p className="meta-label">
                  {ui.step2}
                </p>
                <div className="space-y-2 text-xs">
                  <p className="text-[var(--ink-muted)]">{ui.dominantBagColor}</p>
                  <div className="flex items-center gap-2.5">
                    <span
                      className="inline-block h-6 w-6 shrink-0 rounded-full border border-[var(--line-hairline)]"
                      style={{
                        backgroundColor:
                          exemplar.ml?.dominantColorHex || "var(--line-hairline)",
                      }}
                    />
                    <span className="font-medium text-[var(--ink-primary)]">
                      {labelFor(exemplar.taxonomy.bagColor, taxonomy.bagColor, locale)}
                    </span>
                    {exemplar.ml?.dominantColorHex && (
                      <span className="mono-meta text-[11px] text-[var(--ink-muted)]">
                        {exemplar.ml.dominantColorHex}
                      </span>
                    )}
                  </div>
                </div>

                <div className="space-y-2 pt-2 text-xs">
                  <p className="text-[var(--ink-muted)]">{ui.printedTextOcr}</p>
                  {exemplar.ml?.ocrTokens && exemplar.ml.ocrTokens.length > 0 ? (
                    <div className="flex flex-wrap gap-1.5">
                      {exemplar.ml.ocrTokens.slice(0, 5).map((tok, i) => (
                        <span
                          key={`${tok}-${i}`}
                          className="mono-meta rounded border border-[var(--line-hairline)] bg-[var(--bg-paper)] px-2 py-0.5 text-[11px]"
                        >
                          {tok}
                        </span>
                      ))}
                    </div>
                  ) : (
                    <p className="text-[var(--ink-muted)]">
                      {ui.noOcrSpotted}
                    </p>
                  )}
                </div>
              </div>
              <p className="mt-4 text-[11px] text-[var(--ink-muted)]">
                {ui.visionExtractNote}
              </p>
            </div>

            <div className="flex flex-col justify-between rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
              <div className="space-y-3">
                <p className="meta-label">
                  {ui.step3}
                </p>
                {exemplarNeighbors.length > 0 ? (
                  <ul className="space-y-2.5">
                    {exemplarNeighbors.map(({ neighbor, specimen }) => (
                      <li key={neighbor.specimenId}>
                        <a
                          href={localizePath(`/specimen/${publicSpecimenKey(specimen)}`, locale)}
                          className="flex items-center gap-2.5 rounded border border-[var(--line-hairline)] bg-[var(--bg-paper)] p-1.5 hover:border-[var(--ink-primary)]"
                        >
                          <img
                            src={mediaUrlFor(specimen.images.w800, mediaBaseUrl)}
                            alt={labelFor(neighbor.bagOrigin, taxonomy.bagOrigin, locale)}
                            className="h-12 w-10 shrink-0 rounded-sm object-cover"
                          />
                          <div className="min-w-0 flex-1 text-xs">
                            <div className="flex items-center justify-between gap-2">
                              <span className="truncate font-medium">
                                {labelFor(neighbor.bagOrigin, taxonomy.bagOrigin, locale)}
                              </span>
                              <span className="mono-meta text-[11px] text-[var(--ink-muted)]">
                                {Math.round(neighbor.similarity * 100)}%
                              </span>
                            </div>
                            <p className="truncate text-[11px] text-[var(--ink-muted)]">
                              {formatNeighborhood(specimen, locale)}
                            </p>
                          </div>
                        </a>
                      </li>
                    ))}
                  </ul>
                ) : (
                  <p className="text-xs text-[var(--ink-muted)]">
                    {ui.tagMoreExamples}
                  </p>
                )}
              </div>
              <p className="mt-4 text-[11px] text-[var(--ink-muted)]">
                {ui.knnNote}
              </p>
            </div>

            <div className="flex flex-col justify-between rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
              <div className="space-y-3">
                <p className="meta-label">
                  {ui.step4}
                </p>
                <dl className="divide-y divide-[var(--line-hairline)] text-xs">
                  <div className="flex items-baseline justify-between gap-2 py-2">
                    <dt className="text-[var(--ink-muted)]">{ui.bagOrigin}</dt>
                    <dd className="mono-meta text-right font-medium text-[var(--ink-primary)]">
                      {formatTagWithSource(
                        exemplar.taxonomy.bagOrigin,
                        taxonomy.bagOrigin,
                        exemplar.ml?.bagOriginSource,
                        exemplar.ml?.bagOriginConfidence,
                        locale
                      )}
                    </dd>
                  </div>
                  <div className="flex items-baseline justify-between gap-2 py-2">
                    <dt className="text-[var(--ink-muted)]">{ui.bagColor}</dt>
                    <dd className="mono-meta text-right text-[var(--ink-primary)]">
                      {formatTagWithSource(
                        exemplar.taxonomy.bagColor,
                        taxonomy.bagColor,
                        exemplar.ml?.bagColorSource,
                        null,
                        locale
                      )}
                    </dd>
                  </div>
                  <div className="flex items-baseline justify-between gap-2 py-2">
                    <dt className="text-[var(--ink-muted)]">{ui.bikeBrand}</dt>
                    <dd className="mono-meta text-right text-[var(--ink-primary)]">
                      {formatTagWithSource(
                        exemplar.taxonomy.bikeBrand,
                        taxonomy.bikeBrand,
                        exemplar.ml?.bikeBrandSource,
                        null,
                        locale
                      )}
                    </dd>
                  </div>
                </dl>
              </div>
              <a
                href={localizePath(`/specimen/${publicSpecimenKey(exemplar)}`, locale)}
                className="mono-meta mt-4 inline-flex items-center justify-center rounded border border-[var(--line-hairline)] bg-[var(--bg-paper)] px-3 py-1.5 text-xs hover:border-[var(--ink-primary)]"
              >
                {ui.openPlate}
              </a>
            </div>
          </div>
        </section>
      )}

      {specimens.length > 0 && (
        <section className="space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div>
              <h2 className="section-title">
                {ui.collectionTitle}
              </h2>
              <p className="mt-1 text-xs text-[var(--ink-muted)]">
                {ui.collectionSubtitle}
              </p>
            </div>
            <div className="flex items-baseline gap-4">
              <button
                type="button"
                onClick={() => setClusterMode("clusters")}
                aria-pressed={clusterMode === "clusters"}
                className="choice"
              >
                {ui.visualClusters}
              </button>
              <button
                type="button"
                onClick={() => setClusterMode("colors")}
                aria-pressed={clusterMode === "colors"}
                className="choice"
              >
                {ui.colorSpectrum}
              </button>
            </div>
          </div>

          {clusterMode === "clusters" ? (
            <div className="grid gap-4 lg:grid-cols-[1fr_280px]">
              <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
                {embeddedPoints.length > 0 ? (
                  <svg
                    viewBox="0 0 760 400"
                    role="img"
                    aria-label={ui.clusterMapAria}
                    className="h-auto w-full"
                  >
                    <rect
                      x={1}
                      y={1}
                      width={758}
                      height={398}
                      rx={4}
                      fill="var(--bg-paper)"
                      stroke="var(--line-hairline)"
                    />
                    <line
                      x1={380}
                      y1={16}
                      x2={380}
                      y2={384}
                      stroke="var(--line-hairline)"
                      strokeDasharray="3 4"
                    />
                    <line
                      x1={16}
                      y1={200}
                      x2={744}
                      y2={200}
                      stroke="var(--line-hairline)"
                      strokeDasharray="3 4"
                    />
                    {embeddedPoints.map((s) => {
                      const cx = (s.ml?.embeddingX ?? 0.5) * 700 + 30;
                      const cy = (1 - (s.ml?.embeddingY ?? 0.5)) * 340 + 30;
                      const isHuman = s.ml?.bagOriginSource === "human";
                      const isSelected = activePoint?.id === s.id;
                      const fill = s.ml?.dominantColorHex || "var(--ink-muted)";
                      return (
                        <circle
                          key={s.id}
                          cx={cx}
                          cy={cy}
                          r={isSelected ? 8 : isHuman ? 6 : 4.5}
                          fill={fill}
                          stroke={isSelected ? "#f59e0b" : isHuman ? "var(--ink-primary)" : "var(--bg-surface)"}
                          strokeWidth={isSelected ? 2.4 : isHuman ? 1.5 : 0.9}
                          className="cursor-pointer transition-all"
                          onMouseEnter={() => setSelectedId(s.id)}
                          onClick={() => setSelectedId(s.id)}
                        >
                          <title>
                            {formatNeighborhood(s, locale)} (
                            {labelFor(s.taxonomy.bagOrigin, taxonomy.bagOrigin, locale)})
                          </title>
                        </circle>
                      );
                    })}
                  </svg>
                ) : (
                  <p className="py-16 text-center text-xs text-[var(--ink-muted)]">
                    {ui.runScanAllNote}
                  </p>
                )}
              </div>

              {activePoint && (
                <div className="flex flex-col justify-between rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
                  <div className="space-y-3">
                    <a
                      href={localizePath(`/specimen/${publicSpecimenKey(activePoint)}`, locale)}
                      className="block overflow-hidden rounded-sm border border-[var(--line-hairline)]"
                    >
                      <img
                        src={mediaUrlFor(activePoint.images.w800, mediaBaseUrl)}
                        alt={formatNeighborhood(activePoint, locale)}
                        className="aspect-[4/5] w-full object-cover"
                      />
                    </a>
                    <div className="space-y-2 text-xs">
                      <div>
                        <p className="font-medium text-[var(--ink-primary)]">
                          {formatNeighborhood(activePoint, locale)}
                        </p>
                        <p className="mono-meta text-[11px] text-[var(--ink-muted)]">
                          {activePoint.capturedAt.slice(0, 10)}
                          {timeOfDayFor(activePoint.capturedAt)
                            ? ` · ${labelFor(timeOfDayFor(activePoint.capturedAt), TIME_OF_DAY_OPTIONS, locale)}`
                            : ""}
                        </p>
                      </div>
                      <dl className="divide-y divide-[var(--line-hairline)] border-t border-[var(--line-hairline)] text-[11px]">
                        {activePoint.taxonomy.bagOrigin && (
                          <div className="flex items-baseline justify-between gap-2 py-1">
                            <dt className="text-[var(--ink-muted)]">{ui.bagOrigin}</dt>
                            <dd className="mono-meta text-right text-[var(--ink-primary)]">
                              {labelFor(activePoint.taxonomy.bagOrigin, taxonomy.bagOrigin, locale)}
                            </dd>
                          </div>
                        )}
                        {activePoint.taxonomy.bagColor && (
                          <div className="flex items-baseline justify-between gap-2 py-1">
                            <dt className="text-[var(--ink-muted)]">{ui.bagColor}</dt>
                            <dd className="mono-meta inline-flex items-center gap-1.5 text-right text-[var(--ink-primary)]">
                              {activePoint.ml?.dominantColorHex && (
                                <span
                                  aria-hidden="true"
                                  className="inline-block h-2 w-2 rounded-full border border-[var(--line-hairline)]"
                                  style={{ backgroundColor: activePoint.ml.dominantColorHex }}
                                />
                              )}
                              {labelFor(activePoint.taxonomy.bagColor, taxonomy.bagColor, locale)}
                            </dd>
                          </div>
                        )}
                        {activePoint.taxonomy.bikeBrand && (
                          <div className="flex items-baseline justify-between gap-2 py-1">
                            <dt className="text-[var(--ink-muted)]">{ui.bikeBrand}</dt>
                            <dd className="mono-meta text-right text-[var(--ink-primary)]">
                              {labelFor(activePoint.taxonomy.bikeBrand, taxonomy.bikeBrand, locale)}
                            </dd>
                          </div>
                        )}
                        {activePoint.taxonomy.saddleFacing && (
                          <div className="flex items-baseline justify-between gap-2 py-1">
                            <dt className="text-[var(--ink-muted)]">
                              {getUiCopy(locale).specimen.rows.facing}
                            </dt>
                            <dd className="mono-meta text-right text-[var(--ink-primary)]">
                              {activePoint.taxonomy.saddleFacing === "right" ? "→ " : "← "}
                              {labelFor(
                                activePoint.taxonomy.saddleFacing,
                                taxonomy.saddleFacing ?? SADDLE_FACING_FALLBACK_OPTIONS,
                                locale
                              )}
                            </dd>
                          </div>
                        )}
                      </dl>
                    </div>
                  </div>
                  <a
                    href={localizePath(`/specimen/${publicSpecimenKey(activePoint)}`, locale)}
                    className="mono-meta mt-4 inline-flex items-center justify-center rounded border border-[var(--line-hairline)] bg-[var(--bg-paper)] px-3 py-1.5 text-xs hover:border-[var(--ink-primary)]"
                  >
                    {ui.openPlate}
                  </a>
                </div>
              )}
            </div>
          ) : (
            <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
              <div className="grid grid-cols-6 gap-1.5 sm:grid-cols-9 md:grid-cols-12">
                {spectrumSpecimens.map((s) => (
                  <a
                    key={s.id}
                    href={localizePath(`/specimen/${publicSpecimenKey(s)}`, locale)}
                    title={`${formatNeighborhood(s, locale)} (${labelFor(s.taxonomy.bagOrigin, taxonomy.bagOrigin, locale)})`}
                    className="group overflow-hidden rounded-sm border border-[var(--line-hairline)]"
                  >
                    <img
                      src={mediaUrlFor(s.images.w800, mediaBaseUrl)}
                      alt={formatNeighborhood(s, locale)}
                      loading="lazy"
                      className="aspect-[4/5] w-full object-cover transition-transform duration-200 group-hover:scale-105"
                    />
                    <div
                      className="h-1.5 w-full"
                      style={{
                        backgroundColor:
                          s.ml?.dominantColorHex || "var(--line-hairline)",
                      }}
                    />
                  </a>
                ))}
              </div>
            </div>
          )}
        </section>
      )}
    </div>
  );
}
