"use client";

import { useState } from "react";
import { PrintPoster } from "@/components/PrintPoster";
import { labelFor, mediaUrlFor } from "@/lib/format";
import {
  type ListingChannel,
  type ListingFacts,
  type ListingLocale,
  MUSE_SKILL,
  listingText,
  museRules,
} from "@/lib/listing";
import { drawListingImage } from "@/lib/print-sheet";
import printPrices from "@/lib/print-prices.json";
import type { BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";
import { type StudioFilterState, loadCanvasImage } from "@/lib/studio-filter";
import {
  type IssuedGrid,
  type StudioGridSize,
  PRINT_SIZES,
  printCodeUrl,
  printMetaFor,
  shortGridUrl,
} from "@/lib/studio-grids";

const CHANNELS: Array<{ id: ListingChannel; label: string }> = [
  { id: "facebook", label: "Facebook + Muse" },
  { id: "marktplaats", label: "Marktplaats" },
];
const LOCALES: ListingLocale[] = ["nl", "en"];

/**
 * The marketplace ad for one print: a preview, and once the print is released,
 * the text, the Muse rules and the picture to paste into the ad.
 */
export function StudioListing({
  size,
  rule,
  plates,
  issued,
  taxonomy,
  mediaBaseUrl,
}: {
  size: StudioGridSize;
  rule: Partial<StudioFilterState>;
  plates: BundleSpecimen[];
  /** The released print, or null while it is still a candidate. */
  issued: IssuedGrid | null;
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
}) {
  const [channel, setChannel] = useState<ListingChannel>("facebook");
  const [locale, setLocale] = useState<ListingLocale>("nl");
  const [status, setStatus] = useState<string | null>(null);

  const cols = Math.round(Math.sqrt(size));
  const url = issued ? printCodeUrl(issued) : null;
  const facts: ListingFacts = {
    count: size,
    wCm: PRINT_SIZES[size].wCm,
    hCm: PRINT_SIZES[size].hCm,
    priceEur: issued?.priceEur ?? printPrices[String(size) as keyof typeof printPrices],
    facing: rule.saddleFacing === "right" ? "right" : "left",
    origin: rule.bagOrigin
      ? { id: rule.bagOrigin, name: labelFor(rule.bagOrigin, taxonomy.bagOrigin, locale) }
      : null,
    colour: rule.bagColor || null,
    bike: rule.bikeBrand ? labelFor(rule.bikeBrand, taxonomy.bikeBrand, locale) : null,
    url: url ? shortGridUrl(url) : null,
  };
  const ad = listingText(facts, channel, locale);

  const copy = async (text: string, done: string) => {
    try {
      await navigator.clipboard.writeText(text);
      setStatus(done);
    } catch {
      setStatus("Could not copy.");
    }
  };

  const downloadImage = async () => {
    setStatus("Rendering...");
    try {
      const imgs = await Promise.all(
        plates.map((p) => loadCanvasImage(mediaUrlFor(p.images.w1600, mediaBaseUrl)))
      );
      const canvas = document.createElement("canvas");
      drawListingImage(canvas, imgs, cols, printMetaFor(issued));
      const a = document.createElement("a");
      a.href = canvas.toDataURL("image/jpeg", 0.9);
      a.download = `dry-listing-${issued?.code ?? "preview"}.jpg`;
      a.click();
      setStatus("Image downloaded.");
    } catch (err) {
      setStatus(err instanceof Error ? err.message : "Could not render the image.");
    }
  };

  return (
    <section className="no-print mx-auto max-w-xl space-y-2">
      <h2 className="section-title">Listing</h2>
      <div className="flex flex-wrap items-center gap-1.5">
        {CHANNELS.map((c) => (
          <button
            key={c.id}
            type="button"
            className="choice"
            data-active={channel === c.id ? "true" : "false"}
            onClick={() => setChannel(c.id)}
          >
            {c.label}
          </button>
        ))}
        <span className="mx-2 h-4 w-px bg-[var(--line-hairline)]" />
        {LOCALES.map((l) => (
          <button
            key={l}
            type="button"
            className="choice"
            data-active={locale === l ? "true" : "false"}
            onClick={() => setLocale(l)}
          >
            {l.toUpperCase()}
          </button>
        ))}
      </div>

      <article className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)]">
        <div className="flex aspect-square items-center justify-center bg-[#e9e8e3]">
          <div className="w-[72%]">
            <PrintPoster plates={plates} cols={cols} meta={printMetaFor(issued)} mediaBaseUrl={mediaBaseUrl} />
          </div>
        </div>
        <div className="space-y-2 p-3">
          <p className="text-sm font-semibold">{ad.title}</p>
          <p className="mono-meta text-sm">€{facts.priceEur}</p>
          <p className="whitespace-pre-line text-sm leading-relaxed">{ad.body}</p>
        </div>
      </article>

      {channel === "facebook" && (
        <p className="text-xs">
          <button type="button" className="text-action" onClick={() => void copy(MUSE_SKILL, "Muse skill copied.")}>
            Copy Muse skill
          </button>
        </p>
      )}

      {issued ? (
        <div className="flex flex-wrap items-center gap-2">
          <button type="button" className="action" onClick={() => void copy(`${ad.title}\n\n${ad.body}`, "Listing copied.")}>
            Copy listing
          </button>
          {channel === "facebook" && (
            <button type="button" className="action" onClick={() => void copy(museRules(facts), "Muse rules copied.")}>
              Copy Muse rules
            </button>
          )}
          <button type="button" className="choice" onClick={() => void downloadImage()}>
            Download image
          </button>
        </div>
      ) : (
        <p className="text-xs text-[var(--ink-muted)]">Release the print to copy this listing.</p>
      )}
      {status && <p className="mono-meta text-xs text-[var(--ink-muted)]">{status}</p>}
    </section>
  );
}
