"use client";

import { useEffect, useMemo, useState } from "react";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import type { Locale } from "@/lib/i18n";
import {
  type WeatherDataset,
  computeWeatherSummary,
  formatMm,
  loadWeatherData,
} from "@/lib/weather";

interface AboutWeatherVizProps {
  locale?: Locale;
}

export function AboutWeatherViz({ locale = "en" }: AboutWeatherVizProps) {
  const { bundle } = useLiveArchive();
  const [weather, setWeather] = useState<WeatherDataset | null>(null);
  const [hoveredMonth, setHoveredMonth] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    loadWeatherData().then((data) => {
      if (active && data) setWeather(data);
    });
    return () => {
      active = false;
    };
  }, []);

  const summary = useMemo(
    () => computeWeatherSummary(bundle.specimens, weather),
    [bundle.specimens, weather]
  );

  if (!summary) return null;

  const isNl = locale === "nl";
  const maxSightings = Math.max(
    1,
    ...summary.months.map((m) => m.totalSightings)
  );
  const maxRain = Math.max(1, ...summary.months.map((m) => m.rainMm));

  const activeMonth =
    (hoveredMonth
      ? summary.months.find((m) => m.month === hoveredMonth)
      : null) ?? null;

  const chartW = 760;
  const chartH = 190;
  const padL = 8;
  const padR = 8;
  const padT = 12;
  const padB = 26;
  const innerW = chartW - padL - padR;
  const innerH = chartH - padT - padB;
  const slotW = summary.months.length > 0 ? innerW / summary.months.length : innerW;

  return (
    <section className="space-y-4">
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <h2 className="section-title">
          {isNl ? "Regen & droge dagen" : "Rain & dry days"}
        </h2>
        <p className="text-xs text-[var(--ink-muted)]">
          {isNl
            ? "Historische Amsterdamse neerslag per dag (Open-Meteo / KNMI)."
            : "Historical Amsterdam daily rainfall matched by capture date (Open-Meteo / KNMI)."}
        </p>
      </div>

      <div className="grid gap-4 sm:grid-cols-3">
        <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
          <p className="text-xs text-[var(--ink-muted)]">
            {isNl ? "Op droge dagen (< 0,2 mm)" : "On dry days (< 0.2 mm)"}
          </p>
          <p className="mono-meta mt-1 text-2xl font-semibold">
            {summary.dryPct}%
          </p>
          <p className="mt-1 text-xs text-[var(--ink-muted)]">
            {isNl
              ? `${summary.dryCount} van ${summary.matchedCount} platen`
              : `${summary.dryCount} of ${summary.matchedCount} plates`}
          </p>
        </div>

        <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
          <p className="text-xs text-[var(--ink-muted)]">
            {isNl ? "Op regendagen" : "On rainy days"}
          </p>
          <p className="mono-meta mt-1 text-2xl font-semibold">
            {summary.rainyPct}%
          </p>
          <p className="mt-1 text-xs text-[var(--ink-muted)]">
            {isNl
              ? `${summary.lightCount} lichte regen, ${summary.wetCount} regen`
              : `${summary.lightCount} light rain, ${summary.wetCount} rain`}
          </p>
        </div>

        <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4">
          <p className="text-xs text-[var(--ink-muted)]">
            {isNl ? "Natste opnamedag" : "Wettest sighting day"}
          </p>
          <p className="mono-meta mt-1 text-2xl font-semibold">
            {summary.wettestDay ? formatMm(summary.wettestDay.mm, locale) : "0 mm"}
          </p>
          <p className="mono-meta mt-1 text-xs text-[var(--ink-muted)]">
            {summary.wettestDay
              ? `${summary.wettestDay.day} · ${summary.wettestDay.count} ${
                  isNl
                    ? summary.wettestDay.count === 1
                      ? "plaat"
                      : "platen"
                    : summary.wettestDay.count === 1
                      ? "plate"
                      : "plates"
                }`
              : ""}
          </p>
        </div>
      </div>

      {/* Monthly rainfall vs. sightings SVG chart */}
      <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4 space-y-3">
        <div className="flex flex-wrap items-baseline justify-between gap-2 text-xs">
          <div className="mono-meta flex flex-wrap items-center gap-4 text-[11px] text-[var(--ink-muted)]">
            <span className="inline-flex items-center gap-1.5">
              <span
                aria-hidden="true"
                className="inline-block h-2 w-2 bg-[var(--ink-primary)]"
              />
              {isNl ? "Waarnemingen (regen)" : "Sightings (rainy day)"}
            </span>
            <span className="inline-flex items-center gap-1.5">
              <span
                aria-hidden="true"
                className="inline-block h-2 w-2 bg-[var(--ink-muted)] opacity-60"
              />
              {isNl ? "Waarnemingen (droog)" : "Sightings (dry day)"}
            </span>
            <span className="inline-flex items-center gap-1.5">
              <span
                aria-hidden="true"
                className="inline-block h-2 w-2 border border-[var(--line-hairline)] bg-[var(--bg-paper)]"
              />
              {isNl ? "Maandneerslag (mm)" : "Monthly rainfall (mm)"}
            </span>
          </div>

          <span className="mono-meta text-[11px] text-[var(--ink-muted)]">
            {activeMonth
              ? isNl
                ? `${activeMonth.month} · ${activeMonth.totalSightings} platen (${activeMonth.drySightings} droog, ${activeMonth.rainSightings} regen) · ${formatMm(activeMonth.rainMm, locale)}`
                : `${activeMonth.month} · ${activeMonth.totalSightings} plates (${activeMonth.drySightings} dry, ${activeMonth.rainSightings} rain) · ${formatMm(activeMonth.rainMm, locale)}`
              : isNl
                ? "Beweeg over een maand voor details."
                : "Hover a month to inspect rainfall and sightings."}
          </span>
        </div>

        <svg
          viewBox={`0 0 ${chartW} ${chartH}`}
          role="img"
          aria-label={
            isNl
              ? "Maandoverzicht van Amsterdamse neerslag en waarnemingen"
              : "Monthly chart of Amsterdam rainfall and covered bike sightings"
          }
          className="h-auto w-full"
          onMouseLeave={() => setHoveredMonth(null)}
        >
          {/* Baseline */}
          <line
            x1={padL}
            y1={padT + innerH}
            x2={chartW - padR}
            y2={padT + innerH}
            stroke="var(--line-hairline)"
            strokeWidth={1}
          />

          {summary.months.map((m, idx) => {
            const x = padL + idx * slotW;
            const barW = Math.max(4, slotW - 4);
            const rainH = (m.rainMm / maxRain) * innerH;
            const totalH = (m.totalSightings / maxSightings) * innerH;
            const rainSightH = (m.rainSightings / maxSightings) * innerH;
            const drySightH = totalH - rainSightH;
            const isHovered = hoveredMonth === m.month;
            // Every quarter, plus the first and last month when no quarter
            // label sits next to them.
            const last = summary.months.length - 1;
            const isQuarter = (i: number) =>
              /-(01|04|07|10)$/.test(summary.months[i].month);
            const showLabel =
              isQuarter(idx) ||
              (idx === 0 && !isQuarter(1)) ||
              (idx === last && !isQuarter(last - 1));

            return (
              <g
                key={m.month}
                onMouseEnter={() => setHoveredMonth(m.month)}
                className="cursor-pointer"
              >
                {/* Invisible full-column hit target */}
                <rect
                  x={x}
                  y={padT}
                  width={slotW}
                  height={innerH + padB}
                  fill="transparent"
                />

                {/* Background rainfall bar */}
                {rainH > 0 && (
                  <rect
                    x={x + 1}
                    y={padT + innerH - rainH}
                    width={barW}
                    height={rainH}
                    fill="var(--bg-paper)"
                    stroke="var(--line-hairline)"
                    strokeWidth={isHovered ? 1.2 : 0.7}
                  />
                )}

                {/* Rainy-day sightings (bottom ink segment) */}
                {rainSightH > 0 && (
                  <rect
                    x={x + barW * 0.25 + 1}
                    y={padT + innerH - rainSightH}
                    width={Math.max(2, barW * 0.5)}
                    height={rainSightH}
                    fill="var(--ink-primary)"
                  />
                )}

                {/* Dry-day sightings (upper muted segment) */}
                {drySightH > 0 && (
                  <rect
                    x={x + barW * 0.25 + 1}
                    y={padT + innerH - totalH}
                    width={Math.max(2, barW * 0.5)}
                    height={drySightH}
                    fill="var(--ink-muted)"
                    fillOpacity={0.65}
                  />
                )}

                {showLabel && (
                  <text
                    x={x + slotW / 2}
                    y={chartH - 6}
                    textAnchor="middle"
                    fill="var(--ink-muted)"
                    fontSize="9"
                    className="mono-meta"
                  >
                    {m.month.slice(2)}
                  </text>
                )}
              </g>
            );
          })}
        </svg>
      </div>
    </section>
  );
}
