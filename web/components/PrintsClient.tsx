"use client";

import { useEffect, useMemo, useState } from "react";
import Link from "next/link";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import { PrintPoster } from "@/components/PrintPoster";
import { type Locale, getUiCopy, localizePath } from "@/lib/i18n";
import type { TaxonomyCatalog } from "@/lib/schema";
import printPrices from "@/lib/print-prices.json";
import {
  type IssuedGrid,
  PRINT_SIZES,
  type StudioGridSize,
  buildPrintableGrids,
  fetchIssuedGrids,
  formatGridNumber,
  printMetaFor,
  ruleLabel,
} from "@/lib/studio-grids";

const SIZES: StudioGridSize[] = [4, 9, 16];

/** One dot per print the archive allows today, then the released prints (adr/0012). */
export function PrintsClient({
  taxonomy,
  mediaBaseUrl,
  locale = "en",
}: {
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
  locale?: Locale;
}) {
  const copy = getUiCopy(locale).prints;
  const { bundle, ready } = useLiveArchive();
  const specimens = bundle.specimens;
  const [grids, setGrids] = useState<IssuedGrid[] | null>(null);
  const [asked, setAsked] = useState(false);

  useEffect(() => {
    setAsked(new URLSearchParams(window.location.search).get("asked") === "1");
    let active = true;
    fetchIssuedGrids()
      .catch(() => [])
      .then((next) => {
        if (active) setGrids(next);
      });
    return () => {
      active = false;
    };
  }, []);

  const byId = useMemo(() => new Map(specimens.map((s) => [s.id, s])), [specimens]);

  // Per size: released prints, then the grids still free to release.
  const sizes = useMemo(() => {
    if (!grids || specimens.length === 0) return null;
    return SIZES.map((size) => ({
      size,
      released: grids.filter((g) => g.print && g.size === size).sort((a, b) => a.number - b.number),
      open: buildPrintableGrids(specimens, size, taxonomy, grids),
    }));
  }, [grids, specimens, taxonomy]);

  const total = sizes?.reduce((sum, s) => sum + s.released.length + s.open.length, 0) ?? 0;
  const noneReleased = sizes?.every((s) => s.released.length === 0) ?? false;

  const released = sizes?.flatMap((s) => s.released).sort((a, b) => a.number - b.number) ?? [];
  const priceAt = (size: StudioGridSize) => printPrices[String(size) as keyof typeof printPrices];

  const releasedPrint = (grid: IssuedGrid) => {
    const plates = grid.plateIds.flatMap((id) => byId.get(id) ?? []);
    const meta = printMetaFor({ size: grid.size, label: ruleLabel(grid.rule, taxonomy), plates }, grid);
    return (
      <li key={grid.id}>
        <Link prefetch={false} href={localizePath(`/grid/${grid.id}`, locale)} className="block space-y-2">
          <PrintPoster plates={plates} cols={Math.sqrt(grid.size)} meta={meta} mediaBaseUrl={mediaBaseUrl} />
          <span className="mono-meta flex justify-between gap-3 text-xs">
            <span>{formatGridNumber(grid.number)}</span>
            <span className="text-[var(--ink-muted)]">
              €{grid.priceEur} · {grid.sold ? copy.sold : copy.available}
            </span>
          </span>
        </Link>
      </li>
    );
  };

  return (
    <div className="space-y-6">
      <p className="mono-meta min-h-4 text-xs text-[var(--ink-muted)]">
        {sizes && `${copy.total(total)}. ${copy.grows} ${copy.legend}`}
      </p>
      <p className="text-sm text-[var(--ink-muted)]">{copy.terms}</p>

      {sizes?.map(({ size, released: out, open }) => (
        <section key={size} className="space-y-2">
          <h2 className="meta-label">
            {PRINT_SIZES[size].wCm}×{PRINT_SIZES[size].hCm} cm · {Math.sqrt(size)}×{Math.sqrt(size)} · €{priceAt(size)} ·{" "}
            {copy.total(out.length + open.length)}
          </h2>
          <div className="flex flex-wrap gap-1.5">
            {out.map((grid) => {
              const label = `${formatGridNumber(grid.number)} · ${grid.sold ? copy.sold : copy.available}`;
              return (
                <Link
                  key={grid.id}
                  prefetch={false}
                  href={localizePath(`/grid/${grid.id}`, locale)}
                  aria-label={label}
                  title={label}
                  className="size-3 rounded-full bg-[var(--ink-primary)]"
                />
              );
            })}
            {open.map((grid) => (
              <span key={grid.id} aria-hidden="true" className="size-3 rounded-full border border-[var(--ink-muted)]" />
            ))}
          </div>
        </section>
      ))}

      {ready && noneReleased && (
        <div className="max-w-sm space-y-3">
          <p className="text-sm text-[var(--ink-primary)]">{copy.empty}</p>
          {asked ? (
            <p role="status" className="mono-meta text-xs">{copy.asked}</p>
          ) : (
            <form method="post" action="/api/waitlist" className="flex items-end gap-3">
              <input type="hidden" name="slot" value="prints" />
              <input type="hidden" name="locale" value={locale} />
              <input type="text" name="company" tabIndex={-1} autoComplete="off" aria-hidden="true" className="hidden" />
              <div className="index-field flex-1">
                <label htmlFor="prints-email" className="index-label">{copy.emailLabel}</label>
                <input id="prints-email" name="email" type="email" autoComplete="email" required className="index-input" />
              </div>
              <button type="submit" className="action shrink-0">{copy.notifyButton}</button>
            </form>
          )}
        </div>
      )}

      {released.length > 0 && (
        <ul className="grid gap-x-4 gap-y-8 sm:grid-cols-2 lg:grid-cols-3">{released.map(releasedPrint)}</ul>
      )}
    </div>
  );
}
