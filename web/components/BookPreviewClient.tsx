"use client";

import { useCallback, useEffect, useMemo, useState } from "react";
import {
  BookDistributionsPage,
  BookMapPage,
  BookMethodPage,
  BookProcessPage,
  BookStatsPage,
  methodVariantForSlotKey,
} from "@/components/BookEditorialPages";
import { DryBookCover } from "@/components/DryBookCover";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import { IndexSelect } from "@/components/ui/IndexSelect";
import {
  type BookPage,
  type BookPlan,
  CURRENT_PLANNER_VERSION,
  ensureBilingualFrontMatter,
  generateBookPlan,
  layoutCapacity,
  layoutGridClass,
  parseBookPlanJson,
} from "@/lib/book-planner";
import { formatNeighborhood, mediaUrlFor } from "@/lib/format";
import { type Locale, getUiCopy } from "@/lib/i18n";
import type { BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";
import { shortPrintCode } from "@/lib/short-code";

interface BookPreviewClientProps {
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
  locale?: Locale;
}

interface SpreadPair {
  spreadIndex: number;
  leftPageIndex: number | null;
  rightPageIndex: number | null;
}

function buildSpreads(pageCount: number): SpreadPair[] {
  if (pageCount <= 0) return [];
  const spreads: SpreadPair[] = [
    { spreadIndex: 0, leftPageIndex: null, rightPageIndex: 0 },
  ];
  for (let i = 1; i < pageCount; i += 2) {
    spreads.push({
      spreadIndex: spreads.length,
      leftPageIndex: i,
      rightPageIndex: i + 1 < pageCount ? i + 1 : null,
    });
  }
  return spreads;
}

export function BookPreviewClient({
  taxonomy,
  mediaBaseUrl,
  locale = "en",
}: BookPreviewClientProps) {
  const ui = getUiCopy(locale).print.viewer;
  const { bundle, isLoading } = useLiveArchive();
  const specimens = bundle.specimens;

  const [savedPlan, setSavedPlan] = useState<BookPlan | null>(null);
  const [planChecked, setPlanChecked] = useState(false);
  const [viewMode, setViewMode] = useState<"spreads" | "overview">("spreads");
  const [spreadIndex, setSpreadIndex] = useState(0);

  useEffect(() => {
    let active = true;
    fetch("/api/book-preview.json")
      .then((res) => (res.ok ? res.json() : null))
      .then((payload: { exists?: boolean; plan?: unknown } | null) => {
        if (!active) return;
        if (payload?.exists && payload.plan) {
          const parsed = parseBookPlanJson(JSON.stringify(payload.plan));
          if (parsed && parsed.pages.length > 0) {
            setSavedPlan(ensureBilingualFrontMatter(parsed));
          }
        }
      })
      .catch(() => {
        // Fall back to live generated dummy below.
      })
      .finally(() => {
        if (active) setPlanChecked(true);
      });
    return () => {
      active = false;
    };
  }, []);

  const specimenById = useMemo(() => {
    const map = new Map<string, BundleSpecimen>();
    for (const s of specimens) {
      map.set(s.id, s);
    }
    return map;
  }, [specimens]);

  const plan = useMemo<BookPlan | null>(() => {
    if (
      savedPlan &&
      savedPlan.pages.length > 0 &&
      (savedPlan.plannerVersion ?? 1) >= CURRENT_PLANNER_VERSION
    ) {
      return savedPlan;
    }
    if (!planChecked || specimens.length === 0) return null;
    // Upgrade older saved plans automatically to the latest planner while preserving
    // all curated pins, exclusions, cover choice, and custom texts.
    return generateBookPlan(specimens, taxonomy, {
      targetPages: savedPlan?.targetPages ?? 100,
      grouping: savedPlan?.grouping ?? "bagOrigin",
      preset: savedPlan?.preset ?? "editorial100",
      highResOnly: false,
      facingAlignment: savedPlan?.facingAlignment ?? "gutter",
      scaleMatching: savedPlan?.scaleMatching ?? "cluster",
      separateNightSection: savedPlan?.separateNightSection ?? true,
      includeSectionPages: true,
      coverSpecimenId: savedPlan?.coverSpecimenId ?? null,
      pinnedHeroIds: savedPlan?.pinnedHeroIds ?? [],
      pinned2x2Ids: savedPlan?.pinned2x2Ids ?? [],
      excludedIds: savedPlan?.excludedIds ?? [],
      customTexts: savedPlan?.customTexts,
    });
  }, [savedPlan, planChecked, specimens, taxonomy]);

  const spreads = useMemo(
    () => (plan ? buildSpreads(plan.pages.length) : []),
    [plan]
  );

  const safeSpreadIndex = Math.min(
    spreadIndex,
    Math.max(0, spreads.length - 1)
  );
  const currentSpread = spreads[safeSpreadIndex] ?? null;

  const goPrev = useCallback(() => {
    setSpreadIndex((prev) => Math.max(0, prev - 1));
  }, []);

  const goNext = useCallback(() => {
    setSpreadIndex((prev) => Math.min(Math.max(0, spreads.length - 1), prev + 1));
  }, [spreads.length]);

  useEffect(() => {
    if (viewMode !== "spreads" || spreads.length === 0) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.metaKey || e.ctrlKey || e.altKey || e.shiftKey) return;
      const target = e.target as HTMLElement | null;
      if (
        target &&
        (target.tagName === "INPUT" ||
          target.tagName === "TEXTAREA" ||
          target.tagName === "SELECT" ||
          target.isContentEditable)
      ) {
        return;
      }
      if (e.key === "ArrowLeft") {
        e.preventDefault();
        goPrev();
      } else if (e.key === "ArrowRight") {
        e.preventDefault();
        goNext();
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [viewMode, spreads.length, goPrev, goNext]);

  // Build chapter/section jump list mapped to spread indices.
  const jumpOptions = useMemo(() => {
    if (!plan) return [];
    const seen = new Set<number>();
    const opts: Array<{ value: string; label: string }> = [];

    const spreadForPage = (pIdx: number) =>
      pIdx === 0 ? 0 : Math.floor((pIdx + 1) / 2);

    plan.pages.forEach((page, idx) => {
      const sIdx = spreadForPage(idx);
      if (idx === 0) {
        if (!seen.has(sIdx)) {
          seen.add(sIdx);
          opts.push({ value: String(sIdx), label: `p. 1 · ${ui.coverLabel}` });
        }
        return;
      }
      if (
        page.layout === "map" ||
        page.layout === "essay" ||
        page.layout === "process" ||
        page.layout === "stats" ||
        page.layout === "distributions" ||
        page.layout === "section" ||
        page.layout === "colophon"
      ) {
        if (seen.has(sIdx)) return;
        seen.add(sIdx);
        const labelText = page.title?.split(" / ")[0] || page.layout;
        opts.push({
          value: String(sIdx),
          label: `p. ${idx + 1} · ${labelText}`,
        });
      }
    });

    return opts;
  }, [plan, ui.coverLabel]);

  const currentJumpValue = useMemo(() => {
    let active = "0";
    for (const opt of jumpOptions) {
      if (Number(opt.value) <= safeSpreadIndex) {
        active = opt.value;
      }
    }
    return active;
  }, [jumpOptions, safeSpreadIndex]);

  const renderPageContent = (
    page: BookPage,
    pageIndex: number,
    side: "verso" | "recto",
    eager: boolean
  ) => {
    const cap = layoutCapacity(page.layout);
    const pageNum = pageIndex + 1;

    return (
      <div
        className={`relative flex aspect-[4/5] w-full flex-col justify-between overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4 sm:p-6 ${
          side === "verso" ? "md:border-r-0" : ""
        }`}
      >
        {/* Subtle center gutter crease on facing spreads */}
        {pageIndex > 0 && (
          <span
            aria-hidden="true"
            className={`pointer-events-none absolute inset-y-0 hidden w-4 md:block ${
              side === "verso"
                ? "right-0 bg-gradient-to-l from-black/[0.04] to-transparent dark:from-white/[0.04]"
                : "left-0 bg-gradient-to-r from-black/[0.04] to-transparent dark:from-white/[0.04]"
            }`}
          />
        )}

        <div className="my-1 flex min-h-0 flex-1 items-center justify-center overflow-hidden">
          {page.layout === "blank" ? (
            <span className="sr-only">{ui.blankPage}</span>
          ) : page.layout === "essay" && methodVariantForSlotKey(page.slotKey) ? (
            <BookMethodPage
              variant={methodVariantForSlotKey(page.slotKey)!}
              title={page.title}
              subtitle={page.subtitle}
              body={page.body}
              specimens={specimens}
              taxonomy={taxonomy}
              mlSummary={bundle.mlSummary}
              mediaBaseUrl={mediaBaseUrl}
            />
          ) : page.layout === "essay" ? (
            <article className="flex h-full w-full flex-col justify-between gap-2 py-0.5 text-left">
              <div className="space-y-2">
                {page.title && (
                  <h3 className="text-[13px] font-semibold tracking-tight text-[var(--ink-primary)] sm:text-sm">
                    {page.title}
                  </h3>
                )}
                <div className="space-y-2 text-[9.5px] leading-[1.42] text-[var(--ink-primary)] sm:text-[10.5px] sm:leading-[1.48]">
                  {(page.body || "")
                    .split(/\n\n+/)
                    .filter(Boolean)
                    .map((para, i) => (
                      <p key={i}>{para}</p>
                    ))}
                </div>
              </div>
              {page.subtitle && (
                <p className="mono-meta text-[9px] text-[var(--ink-muted)]">
                  {page.subtitle}
                </p>
              )}
            </article>
          ) : page.layout === "process" ? (
            <BookProcessPage
              specimens={specimens}
              taxonomy={taxonomy}
              mlSummary={bundle.mlSummary}
              mediaBaseUrl={mediaBaseUrl}
              title={page.title}
              subtitle={page.subtitle}
            />
          ) : page.layout === "map" ? (
            <BookMapPage
              specimens={specimens}
              title={page.title}
              subtitle={page.subtitle}
              variant={
                page.slotKey === "map-frontispiece" ? "monochrome" : "color"
              }
            />
          ) : page.layout === "stats" ? (
            <BookStatsPage
              specimens={specimens}
              taxonomy={taxonomy}
              title={page.title}
              subtitle={page.subtitle}
            />
          ) : page.layout === "distributions" ? (
            <BookDistributionsPage
              specimens={specimens}
              taxonomy={taxonomy}
              mlSummary={bundle.mlSummary}
              title={page.title}
              subtitle={page.subtitle}
            />
          ) : page.layout === "colophon" ? (
            <div className="flex h-full w-full flex-col justify-end gap-2.5 pb-1 text-left">
              <p className="meta-label text-[9px]">{page.title || "Colophon / Colofon"}</p>
              <div className="mono-meta space-y-2 text-[9.5px] leading-[1.45] text-[var(--ink-muted)] sm:text-[10px]">
                {(page.body || "")
                  .split(/\n\n+/)
                  .filter(Boolean)
                  .map((para, i) => (
                    <p key={i}>{para}</p>
                  ))}
              </div>
            </div>
          ) : page.layout === "section" && pageIndex === 0 ? (
            <div className="flex w-full flex-col items-center justify-center">
              <DryBookCover
                size="lg"
                coverSpecimenId={plan?.coverSpecimenId}
                mediaBaseUrl={mediaBaseUrl}
              />
            </div>
          ) : page.layout === "section" ? (
            <div className="flex w-full max-w-xs flex-col items-center gap-1.5 text-center">
              <h3 className="text-lg font-semibold tracking-tight text-[var(--ink-primary)]">
                {page.title || ""}
              </h3>
              {page.subtitle && (
                <p className="mono-meta text-xs text-[var(--ink-muted)]">
                  {page.subtitle}
                </p>
              )}
            </div>
          ) : (
            <div
              className={`grid ${
                page.layout === "1x1"
                  ? "h-full w-full place-items-center"
                  : `max-h-full w-full ${layoutGridClass(page.layout)}`
              } ${
                page.layout === "1x1"
                  ? "gap-0"
                  : page.layout === "2x2"
                    ? "gap-2.5"
                    : page.layout === "3x3"
                      ? "gap-1.5"
                      : "gap-1"
              }`}
            >
              {Array.from({ length: cap }).map((_, slotIndex) => {
                const specimenId = page.slots[slotIndex] ?? null;
                const specimen = specimenId
                  ? specimenById.get(specimenId) ?? null
                  : null;
                const showCode =
                  Boolean(specimen) &&
                  (page.layout === "1x1" || page.layout === "2x2");
                return (
                  <div
                    key={`${page.id}-slot-${slotIndex}`}
                    className={`flex flex-col ${
                      page.layout === "1x1"
                        ? "h-full max-w-full items-center justify-center"
                        : "w-full"
                    }`}
                  >
                    <div
                      className={`relative aspect-[4/5] overflow-hidden rounded-sm border border-[var(--line-hairline)] bg-[var(--bg-paper)] ${
                        page.layout === "1x1"
                          ? "min-h-0 flex-1 max-w-full"
                          : "w-full"
                      }`}
                    >
                      {specimen && (
                        <img
                          src={mediaUrlFor(
                            page.layout === "1x1"
                              ? specimen.images.w1600
                              : specimen.images.w800,
                            mediaBaseUrl
                          )}
                          alt={formatNeighborhood(specimen, locale)}
                          loading={eager ? "eager" : "lazy"}
                          decoding="async"
                          className="h-full w-full object-cover"
                        />
                      )}
                    </div>
                    {showCode && specimen && (
                      <div className="mono-meta mt-0.5 flex w-full items-baseline justify-between gap-2 text-[8px] leading-none text-[var(--ink-muted)]">
                        <span className="truncate">
                          {page.layout === "1x1" && page.subtitle ? page.subtitle : ""}
                        </span>
                        <span className="shrink-0">{shortPrintCode(specimen)}</span>
                      </div>
                    )}
                  </div>
                );
              })}
            </div>
          )}
        </div>

        {/* Folio number */}
        <div
          className={`mono-meta flex items-center text-[10px] text-[var(--ink-muted)] ${
            side === "verso" ? "justify-start" : "justify-end"
          }`}
        >
          {page.layout === "blank" ||
          pageIndex === 0 ||
          page.slotKey === "map-frontispiece"
            ? ""
            : pageNum}
        </div>
      </div>
    );
  };

  const renderThumbPage = (page: BookPage | null, pageIndex: number | null) => {
    if (!page || pageIndex === null) {
      return (
        <div className="aspect-[4/5] w-full bg-transparent" aria-hidden="true" />
      );
    }
    const cap = layoutCapacity(page.layout);

    return (
      <div className="relative flex aspect-[4/5] w-full items-center justify-center overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-1">
        {page.layout === "blank" ? null : pageIndex === 0 ? (
          <span className="mono-meta text-[8px] uppercase tracking-widest text-[var(--ink-primary)]">
            {ui.coverLabel}
          </span>
        ) : cap > 0 ? (
          <div
            className={`grid w-full max-h-full content-center ${layoutGridClass(page.layout)} gap-[1px]`}
          >
            {page.slots.slice(0, cap).map((id, i) => {
              const s = specimenById.get(id);
              return (
                <div
                  key={`${page.id}-t-${i}`}
                  className="aspect-[4/5] w-full overflow-hidden bg-[var(--bg-paper)]"
                >
                  {s && (
                    <img
                      src={mediaUrlFor(s.images.w800, mediaBaseUrl)}
                      alt=""
                      loading="lazy"
                      decoding="async"
                      className="h-full w-full object-cover"
                    />
                  )}
                </div>
              );
            })}
          </div>
        ) : (
          <span className="mono-meta truncate px-1 text-[8px] uppercase tracking-wider text-[var(--ink-muted)]">
            {page.title?.split(" / ")[0] || page.layout}
          </span>
        )}
      </div>
    );
  };

  if (!plan || !currentSpread) {
    return (
      <section
        aria-label={ui.sectionAria}
        className="border-y border-[var(--line-hairline)] py-10 text-center text-xs text-[var(--ink-muted)]"
      >
        {isLoading || !planChecked || specimens.length === 0
          ? ui.preparing
          : ui.preparing}
      </section>
    );
  }

  const leftPage =
    currentSpread.leftPageIndex !== null
      ? plan.pages[currentSpread.leftPageIndex] ?? null
      : null;
  const rightPage =
    currentSpread.rightPageIndex !== null
      ? plan.pages[currentSpread.rightPageIndex] ?? null
      : null;

  const leftNum =
    currentSpread.leftPageIndex !== null
      ? currentSpread.leftPageIndex + 1
      : null;
  const rightNum =
    currentSpread.rightPageIndex !== null
      ? currentSpread.rightPageIndex + 1
      : null;

  return (
    <section aria-label={ui.sectionAria} className="space-y-5">
      {/* Control bar */}
      <div className="flex flex-wrap items-end justify-between gap-4 border-y border-[var(--line-hairline)] py-4">
        <div className="flex flex-wrap items-baseline gap-5">
          <div className="flex items-baseline gap-4">
            <button
              type="button"
              onClick={() => setViewMode("spreads")}
              aria-pressed={viewMode === "spreads"}
              className="choice"
            >
              {ui.spreadView}
              <span className="choice-count">{spreads.length}</span>
            </button>
            <button
              type="button"
              onClick={() => setViewMode("overview")}
              aria-pressed={viewMode === "overview"}
              className="choice"
            >
              {ui.overviewView}
              <span className="choice-count">{plan.pages.length}p</span>
            </button>
          </div>

          {jumpOptions.length > 0 && (
            <div className="w-48 sm:w-56">
              <IndexSelect
                label={ui.jumpLabel}
                value={currentJumpValue}
                onChange={(val) => {
                  const idx = Number(val);
                  if (Number.isFinite(idx)) {
                    setSpreadIndex(Math.max(0, Math.min(spreads.length - 1, idx)));
                    setViewMode("spreads");
                  }
                }}
                options={jumpOptions}
              />
            </div>
          )}
        </div>

        <div className="flex flex-wrap items-center gap-3">
          <span className="mono-meta text-xs text-[var(--ink-muted)]">
            {ui.pagesCount(plan.pages.length)}
          </span>
          <a href="#print" className="text-action">
            {ui.joinWaitlist}
          </a>
        </div>
      </div>

      {viewMode === "spreads" ? (
        <div className="space-y-4">
          {/* Open book spread stage */}
          <div className="mx-auto w-full max-w-4xl">
            {safeSpreadIndex === 0 && rightPage ? (
              <div className="mx-auto w-full max-w-md">
                <div
                  role="button"
                  tabIndex={0}
                  onClick={goNext}
                  onKeyDown={(e) => {
                    if (e.key === "Enter" || e.key === " ") {
                      e.preventDefault();
                      goNext();
                    }
                  }}
                  aria-label={ui.next}
                  className="cursor-pointer"
                >
                  {renderPageContent(rightPage, 0, "recto", true)}
                </div>
              </div>
            ) : (
              <div className="grid grid-cols-1 gap-4 md:grid-cols-2 md:gap-0">
                <div
                  role={safeSpreadIndex > 0 ? "button" : undefined}
                  tabIndex={safeSpreadIndex > 0 ? 0 : undefined}
                  onClick={safeSpreadIndex > 0 ? goPrev : undefined}
                  onKeyDown={
                    safeSpreadIndex > 0
                      ? (e) => {
                          if (e.key === "Enter" || e.key === " ") {
                            e.preventDefault();
                            goPrev();
                          }
                        }
                      : undefined
                  }
                  aria-label={safeSpreadIndex > 0 ? ui.previous : undefined}
                  className={safeSpreadIndex > 0 ? "cursor-pointer" : ""}
                >
                  {leftPage && currentSpread.leftPageIndex !== null ? (
                    renderPageContent(
                      leftPage,
                      currentSpread.leftPageIndex,
                      "verso",
                      true
                    )
                  ) : (
                    <div className="hidden aspect-[4/5] w-full md:block" />
                  )}
                </div>

                <div
                  role={safeSpreadIndex < spreads.length - 1 ? "button" : undefined}
                  tabIndex={safeSpreadIndex < spreads.length - 1 ? 0 : undefined}
                  onClick={
                    safeSpreadIndex < spreads.length - 1 ? goNext : undefined
                  }
                  onKeyDown={
                    safeSpreadIndex < spreads.length - 1
                      ? (e) => {
                          if (e.key === "Enter" || e.key === " ") {
                            e.preventDefault();
                            goNext();
                          }
                        }
                      : undefined
                  }
                  aria-label={
                    safeSpreadIndex < spreads.length - 1 ? ui.next : undefined
                  }
                  className={
                    safeSpreadIndex < spreads.length - 1 ? "cursor-pointer" : ""
                  }
                >
                  {rightPage && currentSpread.rightPageIndex !== null ? (
                    renderPageContent(
                      rightPage,
                      currentSpread.rightPageIndex,
                      "recto",
                      true
                    )
                  ) : (
                    <div className="hidden aspect-[4/5] w-full border border-[var(--line-hairline)] bg-[var(--bg-paper)] md:block" />
                  )}
                </div>
              </div>
            )}
          </div>

          {/* Spread pager & scrubber */}
          <div className="mx-auto flex w-full max-w-4xl flex-col gap-3">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <button
                type="button"
                onClick={goPrev}
                disabled={safeSpreadIndex === 0}
                className="action disabled:opacity-30"
              >
                {ui.previous}
              </button>

              <div className="mono-meta flex items-center gap-2 text-xs text-[var(--ink-muted)]">
                <span className="text-[var(--ink-primary)]">
                  {safeSpreadIndex === 0
                    ? ui.cover
                    : ui.pageRange(leftNum, rightNum)}
                </span>
                <span>·</span>
                <span>{ui.spreadOf(safeSpreadIndex + 1, spreads.length)}</span>
              </div>

              <button
                type="button"
                onClick={goNext}
                disabled={safeSpreadIndex >= spreads.length - 1}
                className="action disabled:opacity-30"
              >
                {ui.next}
              </button>
            </div>

            <div className="flex items-center gap-3">
              <input
                type="range"
                min={0}
                max={Math.max(0, spreads.length - 1)}
                value={safeSpreadIndex}
                onChange={(e) => setSpreadIndex(Number(e.target.value))}
                aria-label={ui.spreadOf(safeSpreadIndex + 1, spreads.length)}
                className="h-1 w-full cursor-pointer accent-[var(--accent)]"
              />
            </div>

            <p className="mono-meta text-center text-[11px] text-[var(--ink-muted)]">
              {ui.keyboardHint}
            </p>
          </div>
        </div>
      ) : (
        /* Overview contact sheet of all spreads */
        <div className="grid grid-cols-2 gap-4 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-5">
          {spreads.map((sp) => {
            const lPage =
              sp.leftPageIndex !== null ? plan.pages[sp.leftPageIndex] ?? null : null;
            const rPage =
              sp.rightPageIndex !== null
                ? plan.pages[sp.rightPageIndex] ?? null
                : null;
            const isActive = sp.spreadIndex === safeSpreadIndex;
            const lNum = sp.leftPageIndex !== null ? sp.leftPageIndex + 1 : null;
            const rNum = sp.rightPageIndex !== null ? sp.rightPageIndex + 1 : null;

            return (
              <button
                key={sp.spreadIndex}
                type="button"
                onClick={() => {
                  setSpreadIndex(sp.spreadIndex);
                  setViewMode("spreads");
                }}
                className={`group flex flex-col gap-1.5 text-left transition-opacity hover:opacity-90 ${
                  isActive ? "outline-2 outline-offset-4 outline-[var(--accent)]" : ""
                }`}
              >
                <div className="grid w-full grid-cols-2 gap-0">
                  {renderThumbPage(lPage, sp.leftPageIndex)}
                  {renderThumbPage(rPage, sp.rightPageIndex)}
                </div>
                <span className="mono-meta text-[10px] text-[var(--ink-muted)]">
                  {sp.spreadIndex === 0
                    ? `${ui.cover} · p. 1`
                    : ui.pageRange(lNum, rNum)}
                </span>
              </button>
            );
          })}
        </div>
      )}
    </section>
  );
}
