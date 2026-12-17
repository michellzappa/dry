"use client";

import { useEffect, useMemo, useState } from "react";
import Link from "next/link";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import { PrintPoster } from "@/components/PrintPoster";
import { type Locale, getUiCopy, localizePath } from "@/lib/i18n";
import type { TaxonomyCatalog } from "@/lib/schema";
import {
  type IssuedGrid,
  type StudioGridSize,
  buildPrintableGrids,
  fetchIssuedGrids,
  formatGridNumber,
  printCount,
  printMetaFor,
  ruleLabel,
} from "@/lib/studio-grids";

const SIZES: StudioGridSize[] = [4, 9, 16];

/** Released prints, and how many the archive allows today. */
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

  // Released prints plus the grids still free to release, per size.
  const edition = useMemo(() => {
    if (!grids || specimens.length === 0) return null;
    const [two, three, four] = SIZES.map(
      (size) => printCount(grids, size) + buildPrintableGrids(specimens, size, taxonomy, grids).length
    );
    return copy.edition(two, three, four);
  }, [grids, specimens, taxonomy, copy]);

  const byId = useMemo(() => new Map(specimens.map((s) => [s.id, s])), [specimens]);
  const released = (grids ?? []).filter((g) => g.print).sort((a, b) => a.number - b.number);

  return (
    <div className="space-y-6">
      <p className="mono-meta min-h-4 text-xs text-[var(--ink-muted)]">
        {edition && `${edition}. ${copy.grows}`}
      </p>

      {grids && ready && released.length === 0 && (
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

      <ul className="grid gap-x-4 gap-y-8 sm:grid-cols-2 lg:grid-cols-3">
        {released.map((grid) => {
          const plates = grid.plateIds.flatMap((id) => byId.get(id) ?? []);
          const meta = printMetaFor(
            { size: grid.size, label: ruleLabel(grid.rule, taxonomy), plates },
            grid
          );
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
        })}
      </ul>
    </div>
  );
}
