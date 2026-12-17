"use client";

import { useEffect, useState } from "react";
import {
  type IssuedGrid,
  type PrintAsk,
  fetchPrintAsks,
  formatGridNumber,
  setPrintSold,
} from "@/lib/studio-grids";

/** Released prints, who asked about each, and the sold mark. */
export function StudioReleases({
  grids,
  openId,
  status,
  busy,
  onFile,
  onListing,
  onChange,
}: {
  grids: IssuedGrid[];
  openId: string | null;
  /** Progress of a print file download. */
  status: string | null;
  busy: boolean;
  onFile: (grid: IssuedGrid) => void;
  onListing: (id: string) => void;
  onChange: (grid: IssuedGrid) => void;
}) {
  const [asks, setAsks] = useState<PrintAsk[]>([]);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    fetchPrintAsks()
      .then(setAsks)
      .catch(() => setError("Could not load requests."));
  }, []);

  const released = grids.filter((g) => g.print).sort((a, b) => a.number - b.number);
  if (released.length === 0) return null;

  const toggle = async (grid: IssuedGrid) => {
    setError(null);
    try {
      const next = await setPrintSold(grid.id, !grid.sold);
      onChange(next);
      // One print, several marketplaces: a sale leaves ads to take down.
      if (next.sold) setError("Sold. Take down its listings.");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not save.");
    }
  };

  return (
    <section className="no-print space-y-2">
      <h2 className="section-title">Released</h2>
      {error && <p role="alert" className="mono-meta text-xs">{error}</p>}
      {status && <p role="status" className="mono-meta text-xs">{status}</p>}
      <ul className="divide-y divide-[var(--line-hairline)] border-y border-[var(--line-hairline)]">
        {released.map((grid) => (
          <li key={grid.id} className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1 py-2 text-xs">
            <a href={grid.url} className="mono-meta">
              {formatGridNumber(grid.number)} · €{grid.priceEur}
            </a>
            <span className="min-w-0 flex-1 text-[var(--ink-muted)]">
              {asks
                .filter((ask) => ask.grid === grid.number)
                .map((ask) => `${ask.email} (${ask.createdAt.slice(0, 10)})`)
                .join(", ")}
            </span>
            {!grid.sold && (
              <button
                type="button"
                className="text-action"
                aria-expanded={openId === grid.id}
                onClick={() => onListing(grid.id)}
              >
                Listing
              </button>
            )}
            <button type="button" className="text-action" disabled={busy} onClick={() => onFile(grid)}>
              Print file
            </button>
            <button type="button" className="text-action" onClick={() => void toggle(grid)}>
              {grid.sold ? "Mark available" : "Mark sold"}
            </button>
          </li>
        ))}
      </ul>
    </section>
  );
}
