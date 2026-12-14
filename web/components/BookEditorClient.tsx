"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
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
  BOOK_STORAGE_KEY,
  type BookGrouping,
  type BookPage,
  type BookPlan,
  type DensityPreset,
  FACING_ALIGNMENT_OPTIONS,
  type FacingAlignment,
  GROUPING_OPTIONS,
  LAYOUT_OPTIONS,
  PRESET_OPTIONS,
  type PageLayout,
  SCALE_MATCHING_OPTIONS,
  type ScaleMatching,
  changePageLayout,
  countGridBlanks,
  createPageId,
  exportInDesignCsv,
  formatScaleLabel,
  generateBookPlan,
  layoutCapacity,
  layoutGridClass,
  parseBookPlanJson,
  reflowAndFillBlanks,
} from "@/lib/book-planner";
import {
  formatNeighborhood,
  formatTaxonomySummary,
  mediaUrlFor,
  publicSpecimenKey,
} from "@/lib/format";
import type { BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";

interface BookEditorClientProps {
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
}

interface SpreadPair {
  spreadIndex: number;
  leftPageIndex: number | null;
  rightPageIndex: number | null;
}

interface SelectedSlot {
  pageIndex: number;
  slotIndex: number;
  specimenId: string;
}

const TARGET_PAGE_OPTIONS = [
  { id: "64", label: "64 pages" },
  { id: "80", label: "80 pages" },
  { id: "96", label: "96 pages" },
  { id: "100", label: "100 pages" },
  { id: "112", label: "112 pages" },
  { id: "120", label: "120 pages" },
];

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

function downloadTextFile(filename: string, content: string, mime: string) {
  const blob = new Blob([content], { type: mime });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  a.remove();
  URL.revokeObjectURL(url);
}

export function BookEditorClient({
  taxonomy,
  mediaBaseUrl,
}: BookEditorClientProps) {
  const { bundle, isLoading } = useLiveArchive();
  const specimens = bundle.specimens;

  const specimenById = useMemo(() => {
    const map = new Map<string, BundleSpecimen>();
    for (const s of specimens) {
      map.set(s.id, s);
    }
    return map;
  }, [specimens]);

  const [grouping, setGrouping] = useState<BookGrouping>("bagOrigin");
  const [preset, setPreset] = useState<DensityPreset>("editorial100");
  const [targetPages, setTargetPages] = useState<number>(100);
  const [facingAlignment, setFacingAlignment] =
    useState<FacingAlignment>("gutter");
  const [scaleMatching, setScaleMatching] = useState<ScaleMatching>("cluster");
  const [separateNightSection, setSeparateNightSection] =
    useState<boolean>(true);
  const [includeSectionPages, setIncludeSectionPages] = useState<boolean>(false);
  const [highResOnly, setHighResOnly] = useState<boolean>(false);
  const [showCaptions, setShowCaptions] = useState<boolean>(false);
  const [showFacingHints, setShowFacingHints] = useState<boolean>(true);
  const [contextMenu, setContextMenu] = useState<{
    x: number;
    y: number;
    slot: SelectedSlot;
  } | null>(null);
  const touchStartRef = useRef<{ x: number; y: number } | null>(null);
  const lastWheelFlipRef = useRef<number>(0);

  const [plan, setPlan] = useState<BookPlan | null>(null);
  const [history, setHistory] = useState<BookPlan[]>([]);
  const [viewMode, setViewMode] = useState<"spreads" | "flatplan">("spreads");
  const [activeSpreadIndex, setActiveSpreadIndex] = useState<number>(0);
  const [selectedSlot, setSelectedSlot] = useState<SelectedSlot | null>(null);
  const [selectedTrayId, setSelectedTrayId] = useState<string | null>(null);
  const [showTray, setShowTray] = useState<boolean>(false);
  const [statusMessage, setStatusMessage] = useState<string | null>(null);

  const initializedRef = useRef(false);
  const cloudHydratedRef = useRef(false);
  const fileInputRef = useRef<HTMLInputElement | null>(null);

  // Restore saved plan from Cloudflare R2 (/api/book-plan), falling back to localStorage,
  // or auto-generate once live specimens arrive.
  useEffect(() => {
    if (initializedRef.current || specimens.length === 0) return;
    initializedRef.current = true;

    let cancelled = false;

    const applyLoadedPlan = (parsed: BookPlan, sourceLabel: string) => {
      setPlan(parsed);
      setGrouping(parsed.grouping);
      setPreset(parsed.preset);
      setTargetPages(parsed.targetPages);
      setFacingAlignment(parsed.facingAlignment || "gutter");
      setScaleMatching(parsed.scaleMatching || "cluster");
      setSeparateNightSection(parsed.separateNightSection ?? true);
      setStatusMessage(sourceLabel);
    };

    const loadFallbackOrGenerate = () => {
      try {
        const saved = window.localStorage.getItem(BOOK_STORAGE_KEY);
        if (saved) {
          const parsed = parseBookPlanJson(saved);
          if (parsed && parsed.pages.length > 0) {
            applyLoadedPlan(parsed, "Restored saved book plan.");
            cloudHydratedRef.current = true;
            return;
          }
        }
      } catch {
        // Ignore storage errors and generate a fresh dummy.
      }

      const initial = generateBookPlan(specimens, taxonomy, {
        targetPages: 100,
        grouping: "bagOrigin",
        preset: "editorial100",
        highResOnly: false,
        facingAlignment: "gutter",
        scaleMatching: "cluster",
        separateNightSection: true,
        includeSectionPages: false,
      });
      setPlan(initial);
      cloudHydratedRef.current = true;
    };

    fetch("/api/book-plan", { cache: "no-store" })
      .then((res) => (res.ok ? res.text() : null))
      .then((raw) => {
        if (cancelled) return;
        if (raw) {
          const parsed = parseBookPlanJson(raw);
          if (parsed && parsed.pages.length > 0) {
            applyLoadedPlan(parsed, "Synced book plan from Cloudflare R2.");
            cloudHydratedRef.current = true;
            return;
          }
        }
        loadFallbackOrGenerate();
      })
      .catch(() => {
        if (!cancelled) loadFallbackOrGenerate();
      });

    return () => {
      cancelled = true;
    };
  }, [specimens, taxonomy]);

  // Persist every plan update to localStorage + debounced Cloudflare R2 sync.
  useEffect(() => {
    if (!plan) return;
    const serialized = JSON.stringify(plan);
    try {
      window.localStorage.setItem(BOOK_STORAGE_KEY, serialized);
    } catch {
      // Ignore quota errors.
    }
    if (!cloudHydratedRef.current) return;

    const timer = window.setTimeout(() => {
      fetch("/api/book-plan", {
        method: "PUT",
        headers: { "Content-Type": "application/json" },
        body: serialized,
      })
        .then((res) => {
          if (res.ok) {
            setStatusMessage(
              `Synced to R2 (${plan.pages.length}p${
                (plan.pinnedHeroIds?.length ?? 0) > 0
                  ? ` · ${plan.pinnedHeroIds?.length} pinned 1x1`
                  : ""
              }).`
            );
          }
        })
        .catch(() => {
          // LocalStorage backup remains intact if offline.
        });
    }, 800);

    return () => window.clearTimeout(timer);
  }, [plan]);

  const updatePlan = useCallback((updater: (prev: BookPlan) => BookPlan) => {
    setPlan((prev) => {
      if (!prev) return prev;
      const next = updater(prev);
      if (next === prev) return prev;
      setHistory((h) => [...h.slice(-29), prev]);
      return {
        ...next,
        updatedAt: new Date().toISOString(),
      };
    });
  }, []);

  const handleUndo = useCallback(() => {
    setHistory((prev) => {
      if (prev.length === 0) return prev;
      const previousPlan = prev[prev.length - 1];
      setPlan(previousPlan);
      setSelectedSlot(null);
      setStatusMessage("Undid last change.");
      return prev.slice(0, -1);
    });
  }, []);

  const handleRegenerate = useCallback(() => {
    if (specimens.length === 0) return;
    const next = generateBookPlan(specimens, taxonomy, {
      targetPages,
      grouping,
      preset,
      highResOnly,
      facingAlignment,
      scaleMatching,
      separateNightSection,
      includeSectionPages,
      coverSpecimenId: plan?.coverSpecimenId ?? null,
      pinnedHeroIds: plan?.pinnedHeroIds ?? [],
      pinned2x2Ids: plan?.pinned2x2Ids ?? [],
      excludedIds: plan?.excludedIds ?? [],
      customTexts: plan?.customTexts,
    });
    setPlan((prev) => {
      if (prev) setHistory((h) => [...h.slice(-29), prev]);
      return next;
    });
    setActiveSpreadIndex(0);
    setSelectedSlot(null);
    setContextMenu(null);
    const pinCount = next.pinnedHeroIds?.length ?? 0;
    setStatusMessage(
      `Generated ${next.pages.length} pages (${preset === "editorial100" ? "editorial mix" : preset})${
        pinCount > 0 ? ` · kept ${pinCount} pinned 1x1` : ""
      }.`
    );
  }, [
    specimens,
    taxonomy,
    targetPages,
    grouping,
    preset,
    highResOnly,
    facingAlignment,
    scaleMatching,
    separateNightSection,
    includeSectionPages,
    plan?.coverSpecimenId,
    plan?.pinnedHeroIds,
    plan?.pinned2x2Ids,
    plan?.excludedIds,
    plan?.customTexts,
  ]);

  const spreads = useMemo(
    () => buildSpreads(plan?.pages.length ?? 0),
    [plan?.pages.length]
  );

  // Clamp activeSpreadIndex if pages were deleted.
  useEffect(() => {
    if (spreads.length > 0 && activeSpreadIndex >= spreads.length) {
      setActiveSpreadIndex(spreads.length - 1);
    }
  }, [spreads.length, activeSpreadIndex]);

  // Keyboard navigation between spreads.
  useEffect(() => {
    const onKeyDown = (event: KeyboardEvent) => {
      const target = event.target as HTMLElement | null;
      if (
        target &&
        (target.tagName === "INPUT" ||
          target.tagName === "TEXTAREA" ||
          target.tagName === "SELECT" ||
          target.isContentEditable)
      ) {
        return;
      }
      if (viewMode !== "spreads") return;
      if (event.key === "ArrowRight") {
        event.preventDefault();
        setActiveSpreadIndex((i) => Math.min(spreads.length - 1, i + 1));
      } else if (event.key === "ArrowLeft") {
        event.preventDefault();
        setActiveSpreadIndex((i) => Math.max(0, i - 1));
      } else if (event.key === "Escape") {
        setSelectedSlot(null);
        setSelectedTrayId(null);
        setContextMenu(null);
      }
    };
    const onPointerDown = () => {
      setContextMenu(null);
    };
    window.addEventListener("keydown", onKeyDown);
    window.addEventListener("click", onPointerDown);
    return () => {
      window.removeEventListener("keydown", onKeyDown);
      window.removeEventListener("click", onPointerDown);
    };
  }, [viewMode, spreads.length]);

  const placedIds = useMemo(() => {
    const set = new Set<string>();
    if (!plan) return set;
    for (const page of plan.pages) {
      for (const id of page.slots) {
        set.add(id);
      }
    }
    return set;
  }, [plan]);

  const unplacedSpecimens = useMemo(
    () => specimens.filter((s) => !placedIds.has(s.id)),
    [specimens, placedIds]
  );

  const layoutCounts = useMemo(() => {
    const counts: Record<PageLayout, number> = {
      "1x1": 0,
      "2x2": 0,
      "3x3": 0,
      "4x4": 0,
      section: 0,
      blank: 0,
      essay: 0,
      process: 0,
      map: 0,
      stats: 0,
      distributions: 0,
      colophon: 0,
    };
    if (!plan) return counts;
    for (const p of plan.pages) {
      counts[p.layout] += 1;
    }
    return counts;
  }, [plan]);

  const currentSpread = spreads[activeSpreadIndex] ?? null;

  const handlePageLayoutChange = (pageIndex: number, newLayout: PageLayout) => {
    updatePlan((prev) => ({
      ...prev,
      pages: changePageLayout(prev.pages, pageIndex, newLayout),
    }));
    setSelectedSlot(null);
  };

  const handleMovePage = (pageIndex: number, delta: -1 | 1) => {
    const targetIndex = pageIndex + delta;
    if (!plan || targetIndex < 0 || targetIndex >= plan.pages.length) return;
    updatePlan((prev) => {
      const next = [...prev.pages];
      const [moved] = next.splice(pageIndex, 1);
      next.splice(targetIndex, 0, moved);
      return { ...prev, pages: next };
    });
    setSelectedSlot(null);
  };

  const handleInsertPage = (afterIndex: number, layout: PageLayout = "2x2") => {
    updatePlan((prev) => {
      const next = [...prev.pages];
      next.splice(afterIndex + 1, 0, {
        id: createPageId(),
        layout,
        title: layout === "section" ? "New section" : undefined,
        slots: [],
      });
      return { ...prev, pages: next };
    });
  };

  const handleDeletePage = (pageIndex: number) => {
    if (!plan || plan.pages.length <= 1) return;
    updatePlan((prev) => {
      const next = [...prev.pages];
      next.splice(pageIndex, 1);
      return { ...prev, pages: next };
    });
    setSelectedSlot(null);
  };

  const handleUpdatePageText = (
    pageIndex: number,
    field: "title" | "subtitle" | "body",
    value: string
  ) => {
    updatePlan((prev) => {
      const next = [...prev.pages];
      const updated = { ...next[pageIndex], [field]: value };
      next[pageIndex] = updated;
      const customTexts = { ...(prev.customTexts ?? {}) };
      if (updated.slotKey) {
        customTexts[updated.slotKey] = {
          ...(customTexts[updated.slotKey] ?? {}),
          [field]: value,
        };
      }
      return { ...prev, pages: next, customTexts };
    });
  };

  const handleSlotClick = (
    pageIndex: number,
    slotIndex: number,
    specimenId: string | null
  ) => {
    // If an unplaced plate is selected from the tray, place it into this slot.
    if (selectedTrayId) {
      updatePlan((prev) => {
        const nextPages = prev.pages.map((p) => ({ ...p, slots: [...p.slots] }));
        const page = nextPages[pageIndex];
        if (!page) return prev;
        if (slotIndex < page.slots.length) {
          page.slots[slotIndex] = selectedTrayId;
        } else {
          page.slots.push(selectedTrayId);
        }
        return {
          ...prev,
          pages: nextPages,
          excludedIds: prev.excludedIds.filter((id) => id !== selectedTrayId),
        };
      });
      setSelectedTrayId(null);
      setSelectedSlot(null);
      return;
    }

    // If a slot is already selected, swap or move into the clicked slot.
    if (selectedSlot) {
      if (
        selectedSlot.pageIndex === pageIndex &&
        selectedSlot.slotIndex === slotIndex
      ) {
        setSelectedSlot(null);
        return;
      }

      updatePlan((prev) => {
        const nextPages = prev.pages.map((p) => ({ ...p, slots: [...p.slots] }));
        const fromPage = nextPages[selectedSlot.pageIndex];
        const toPage = nextPages[pageIndex];
        if (!fromPage || !toPage) return prev;

        const movingId = fromPage.slots[selectedSlot.slotIndex];
        if (!movingId) return prev;

        if (specimenId && slotIndex < toPage.slots.length) {
          // Swap
          const targetId = toPage.slots[slotIndex];
          fromPage.slots[selectedSlot.slotIndex] = targetId;
          toPage.slots[slotIndex] = movingId;
        } else {
          // Move into empty slot
          fromPage.slots.splice(selectedSlot.slotIndex, 1);
          toPage.slots.push(movingId);
        }
        return { ...prev, pages: nextPages };
      });
      setSelectedSlot(null);
      return;
    }

    if (specimenId) {
      setSelectedSlot({ pageIndex, slotIndex, specimenId });
    }
  };

  const gridBlanksCount = useMemo(
    () => (plan ? countGridBlanks(plan.pages) : 0),
    [plan]
  );

  const handleReflowBlanks = () => {
    updatePlan((prev) => ({
      ...prev,
      pages: reflowAndFillBlanks(
        prev.pages,
        specimenById,
        facingAlignment,
        undefined,
        scaleMatching
      ),
    }));
    setSelectedSlot(null);
    setContextMenu(null);
    setStatusMessage("Filled blank grid slots with matching direction and scale.");
  };

  const pinnedHeroSet = useMemo(
    () => new Set(plan?.pinnedHeroIds ?? []),
    [plan?.pinnedHeroIds]
  );

  const pinned2x2Set = useMemo(
    () => new Set(plan?.pinned2x2Ids ?? []),
    [plan?.pinned2x2Ids]
  );

  const pinSlotTo2x2 = (slot: SelectedSlot) => {
    const { specimenId } = slot;
    updatePlan((prev) => {
      const nextHero = (prev.pinnedHeroIds ?? []).filter(
        (id) => id !== specimenId
      );
      const cur2x2 = prev.pinned2x2Ids ?? [];
      const next2x2 = cur2x2.includes(specimenId)
        ? cur2x2
        : [...cur2x2, specimenId];
      return generateBookPlan(specimens, taxonomy, {
        targetPages,
        grouping,
        preset,
        highResOnly,
        facingAlignment,
        scaleMatching,
        separateNightSection,
        includeSectionPages,
        coverSpecimenId: prev.coverSpecimenId ?? null,
        pinnedHeroIds: nextHero,
        pinned2x2Ids: next2x2,
        excludedIds: prev.excludedIds,
        customTexts: prev.customTexts,
      });
    });
    setSelectedSlot(null);
    setContextMenu(null);
    setStatusMessage("Pinned plate to 2x2 group (saved to R2).");
  };

  const unpin2x2 = (specimenId: string) => {
    updatePlan((prev) => ({
      ...prev,
      pinned2x2Ids: (prev.pinned2x2Ids ?? []).filter((id) => id !== specimenId),
    }));
    setContextMenu(null);
    setStatusMessage("Unpinned from 2x2.");
  };

  const promoteSlotToHero = (slot: SelectedSlot) => {
    const { pageIndex, slotIndex, specimenId } = slot;
    updatePlan((prev) => {
      const nextPages = prev.pages.map((p) => ({ ...p, slots: [...p.slots] }));
      const sourcePage = nextPages[pageIndex];
      if (!sourcePage) return prev;
      const pinned = prev.pinnedHeroIds ?? [];
      const nextPinned = pinned.includes(specimenId)
        ? pinned
        : [...pinned, specimenId];

      // If already a 1x1 page, just pin it so it survives future regenerations.
      if (sourcePage.layout === "1x1") {
        return { ...prev, pinnedHeroIds: nextPinned };
      }

      sourcePage.slots.splice(slotIndex, 1);
      const heroPage: BookPage = {
        id: createPageId(),
        layout: "1x1",
        title: sourcePage.title,
        slots: [specimenId],
      };
      nextPages.splice(pageIndex, 0, heroPage);
      const reflowed = reflowAndFillBlanks(
        nextPages,
        specimenById,
        facingAlignment,
        new Set([heroPage.id]),
        scaleMatching
      );
      return { ...prev, pages: reflowed, pinnedHeroIds: nextPinned };
    });
    setSelectedSlot(null);
    setContextMenu(null);
    setStatusMessage("Pinned plate as 1x1 hero (saved across regenerations) and filled the blank slot.");
  };

  const unpinHero = (specimenId: string) => {
    updatePlan((prev) => ({
      ...prev,
      pinnedHeroIds: (prev.pinnedHeroIds ?? []).filter((id) => id !== specimenId),
    }));
    setContextMenu(null);
    setStatusMessage("Unpinned 1x1 hero.");
  };

  const removeSlotToTray = (slot: SelectedSlot) => {
    const { pageIndex, slotIndex, specimenId } = slot;
    updatePlan((prev) => {
      const nextPages = prev.pages.map((p) => ({ ...p, slots: [...p.slots] }));
      nextPages[pageIndex]?.slots.splice(slotIndex, 1);
      const reflowed = reflowAndFillBlanks(
        nextPages,
        specimenById,
        facingAlignment,
        undefined,
        scaleMatching
      );
      const excluded = prev.excludedIds.includes(specimenId)
        ? prev.excludedIds
        : [...prev.excludedIds, specimenId];
      const nextPinned = (prev.pinnedHeroIds ?? []).filter(
        (id) => id !== specimenId
      );
      return {
        ...prev,
        pages: reflowed,
        pinnedHeroIds: nextPinned,
        excludedIds: excluded,
      };
    });
    setSelectedSlot(null);
    setContextMenu(null);
    setShowTray(true);
    setStatusMessage("Moved plate to tray and filled the blank slot.");
  };

  const setSpecimenAsCover = (specimenId: string) => {
    updatePlan((prev) => ({
      ...prev,
      coverSpecimenId: specimenId,
    }));
    setContextMenu(null);
    setStatusMessage("Updated Volume I cover plate.");
  };

  const handlePromoteSelectedToHero = () => {
    if (!selectedSlot || !plan) return;
    promoteSlotToHero(selectedSlot);
  };

  const handleRemoveSelectedToTray = () => {
    if (!selectedSlot) return;
    removeSlotToTray(selectedSlot);
  };

  const handleSpreadTouchStart = (e: React.TouchEvent<HTMLDivElement>) => {
    const touch = e.touches[0];
    if (!touch) return;
    touchStartRef.current = { x: touch.clientX, y: touch.clientY };
  };

  const handleSpreadTouchEnd = (e: React.TouchEvent<HTMLDivElement>) => {
    const start = touchStartRef.current;
    touchStartRef.current = null;
    const touch = e.changedTouches[0];
    if (!start || !touch) return;
    const dx = touch.clientX - start.x;
    const dy = touch.clientY - start.y;
    if (Math.abs(dx) < 48 || Math.abs(dx) < Math.abs(dy) * 1.3) return;
    if (dx < 0) {
      setActiveSpreadIndex((i) => Math.min(spreads.length - 1, i + 1));
    } else {
      setActiveSpreadIndex((i) => Math.max(0, i - 1));
    }
  };

  const handleSpreadWheel = (e: React.WheelEvent<HTMLDivElement>) => {
    if (Math.abs(e.deltaX) < 36 || Math.abs(e.deltaX) < Math.abs(e.deltaY) * 1.5) {
      return;
    }
    const now = Date.now();
    if (now - lastWheelFlipRef.current < 380) return;
    lastWheelFlipRef.current = now;
    if (e.deltaX > 0) {
      setActiveSpreadIndex((i) => Math.min(spreads.length - 1, i + 1));
    } else {
      setActiveSpreadIndex((i) => Math.max(0, i - 1));
    }
  };

  const handleExportJson = () => {
    if (!plan) return;
    downloadTextFile(
      "dry-book-plan.json",
      JSON.stringify(plan, null, 2) + "\n",
      "application/json"
    );
    setStatusMessage("Saved dry-book-plan.json.");
  };

  const handleExportCsv = () => {
    if (!plan) return;
    const csv = exportInDesignCsv(plan, specimenById, taxonomy);
    downloadTextFile("dry-book-sequence.csv", csv, "text/csv;charset=utf-8");
    setStatusMessage("Exported dry-book-sequence.csv for InDesign.");
  };

  const handleImportJson = async (
    event: React.ChangeEvent<HTMLInputElement>
  ) => {
    const file = event.target.files?.[0];
    event.target.value = "";
    if (!file) return;
    const text = await file.text();
    const parsed = parseBookPlanJson(text);
    if (!parsed) {
      setStatusMessage("Could not read book plan JSON.");
      return;
    }
    setPlan((prev) => {
      if (prev) setHistory((h) => [...h.slice(-29), prev]);
      return parsed;
    });
    setGrouping(parsed.grouping);
    setPreset(parsed.preset);
    setTargetPages(parsed.targetPages);
    setActiveSpreadIndex(0);
    setSelectedSlot(null);
    setStatusMessage(`Loaded ${parsed.pages.length} pages from ${file.name}.`);
  };

  const selectedSpecimen = selectedSlot
    ? specimenById.get(selectedSlot.specimenId) ?? null
    : null;

  const renderPageCanvas = (pageIndex: number, side: "verso" | "recto") => {
    if (!plan) return null;
    const page = plan.pages[pageIndex];
    if (!page) return null;
    const pageNum = pageIndex + 1;
    const cap = layoutCapacity(page.layout);

    return (
      <div className="flex min-w-0 flex-col gap-2">
        {/* Per-page controls */}
        <div className="no-print flex flex-wrap items-center justify-between gap-2 border-b border-[var(--line-hairline)] pb-1.5">
          <div className="flex flex-wrap items-center gap-2.5">
            <span className="mono-meta text-xs text-[var(--ink-primary)]">
              p.{pageNum}
            </span>
            {LAYOUT_OPTIONS.map((opt) => (
              <button
                key={opt.id}
                type="button"
                onClick={() => handlePageLayoutChange(pageIndex, opt.id)}
                aria-pressed={page.layout === opt.id}
                className="choice text-xs"
              >
                {opt.label}
              </button>
            ))}
          </div>
          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={() => handleMovePage(pageIndex, -1)}
              disabled={pageIndex === 0}
              className="text-action disabled:opacity-30"
              title="Move page earlier"
            >
              Prev
            </button>
            <button
              type="button"
              onClick={() => handleMovePage(pageIndex, 1)}
              disabled={pageIndex >= plan.pages.length - 1}
              className="text-action disabled:opacity-30"
              title="Move page later"
            >
              Next
            </button>
            <button
              type="button"
              onClick={() => handleInsertPage(pageIndex, "2x2")}
              className="text-action"
              title="Insert new page after this page"
            >
              +Page
            </button>
            <button
              type="button"
              onClick={() => handleDeletePage(pageIndex)}
              disabled={plan.pages.length <= 1}
              className="text-action disabled:opacity-30"
              title="Delete page"
            >
              Del
            </button>
          </div>
        </div>

        {/* Physical page frame (strict 4:5 portrait book proportion, identical height on both sides) */}
        <div
          className={`relative flex aspect-[4/5] w-full flex-col justify-between overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-4 sm:p-6 ${
            side === "verso" ? "lg:border-r-0" : ""
          }`}
        >
          {/* Page body */}
          <div className="my-1 flex min-h-0 flex-1 items-center justify-center overflow-hidden">
            {page.layout === "blank" ? (
              <span className="mono-meta text-[11px] uppercase tracking-widest text-[var(--ink-muted)]">
                Blank page
              </span>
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
              <div className="flex h-full w-full flex-col justify-between gap-3 py-2 text-left">
                <div className="space-y-1">
                  <input
                    type="text"
                    value={page.title || ""}
                    onChange={(e) =>
                      handleUpdatePageText(pageIndex, "title", e.target.value)
                    }
                    placeholder="Title"
                    aria-label={`Essay title for page ${pageNum}`}
                    className="index-input text-base font-semibold tracking-tight"
                  />
                </div>
                <textarea
                  value={page.body || ""}
                  onChange={(e) =>
                    handleUpdatePageText(pageIndex, "body", e.target.value)
                  }
                  aria-label={`Essay text for page ${pageNum}`}
                  className="h-full w-full flex-1 resize-none border-0 bg-transparent text-xs leading-relaxed text-[var(--ink-primary)] focus:outline-none sm:text-[13px]"
                />
                <input
                  type="text"
                  value={page.subtitle || ""}
                  onChange={(e) =>
                    handleUpdatePageText(pageIndex, "subtitle", e.target.value)
                  }
                  placeholder="Signature"
                  aria-label={`Essay signature for page ${pageNum}`}
                  className="index-input mono-meta text-[11px] text-[var(--ink-muted)]"
                />
              </div>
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
              <div className="flex h-full w-full flex-col justify-end gap-3 pb-4 text-left">
                <p className="meta-label">{page.title || "Colophon"}</p>
                <textarea
                  value={page.body || ""}
                  onChange={(e) =>
                    handleUpdatePageText(pageIndex, "body", e.target.value)
                  }
                  rows={8}
                  aria-label={`Colophon text for page ${pageNum}`}
                  className="mono-meta w-full resize-none border-0 bg-transparent text-[11px] leading-relaxed text-[var(--ink-muted)] focus:outline-none"
                />
              </div>
            ) : page.layout === "section" && pageIndex === 0 ? (
              <div className="flex w-full flex-col items-center gap-4">
                <DryBookCover
                  size="lg"
                  coverSpecimenId={plan.coverSpecimenId}
                  mediaBaseUrl={mediaBaseUrl}
                />
              </div>
            ) : page.layout === "section" ? (
              <div className="flex w-full max-w-xs flex-col items-center gap-2 text-center">
                <input
                  type="text"
                  value={page.title || ""}
                  onChange={(e) =>
                    handleUpdatePageText(pageIndex, "title", e.target.value)
                  }
                  aria-label={`Section title for page ${pageNum}`}
                  className="index-input text-center text-lg font-semibold tracking-tight"
                />
                <input
                  type="text"
                  value={page.subtitle || ""}
                  onChange={(e) =>
                    handleUpdatePageText(pageIndex, "subtitle", e.target.value)
                  }
                  placeholder="Subtitle"
                  aria-label={`Section subtitle for page ${pageNum}`}
                  className="index-input mono-meta text-center text-xs text-[var(--ink-muted)]"
                />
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
                  const isSelected =
                    selectedSlot?.pageIndex === pageIndex &&
                    selectedSlot?.slotIndex === slotIndex;
                  const isLowResHero =
                    page.layout === "1x1" &&
                    specimen?.framing.belowResolutionFloor;

                  return (
                    <button
                      key={`${page.id}-slot-${slotIndex}`}
                      type="button"
                      onClick={() =>
                        handleSlotClick(pageIndex, slotIndex, specimenId)
                      }
                      onContextMenu={(e) => {
                        if (!specimenId) return;
                        e.preventDefault();
                        const slot = { pageIndex, slotIndex, specimenId };
                        setSelectedSlot(slot);
                        setContextMenu({
                          x: Math.min(e.clientX, window.innerWidth - 220),
                          y: Math.min(e.clientY, window.innerHeight - 190),
                          slot,
                        });
                      }}
                      className={`group relative flex flex-col text-left transition-opacity ${
                        page.layout === "1x1"
                          ? "h-full max-w-full items-center justify-center"
                          : ""
                      } ${
                        isSelected
                          ? "outline-2 outline-offset-2 outline-[var(--accent)]"
                          : "hover:opacity-90"
                      }`}
                    >
                      <div
                        className={`relative aspect-[4/5] overflow-hidden rounded-sm border border-[var(--line-hairline)] bg-[var(--bg-paper)] ${
                          page.layout === "1x1" ? "h-full max-w-full" : "w-full"
                        }`}
                      >
                        {specimen ? (
                          <>
                            <img
                              src={mediaUrlFor(
                                page.layout === "1x1"
                                  ? specimen.images.w1600
                                  : specimen.images.w800,
                                mediaBaseUrl
                              )}
                              alt={formatNeighborhood(specimen)}
                              loading="lazy"
                              className="h-full w-full object-cover"
                            />
                            {isLowResHero && (
                              <span
                                title={`Below 1600px print floor (${specimen.framing.effectiveLongEdgePx}px)`}
                                className="mono-meta absolute right-1.5 top-1.5 bg-[var(--bg-surface)] px-1.5 py-0.5 text-[10px] text-[var(--ink-primary)] border border-[var(--line-hairline)]"
                              >
                                {specimen.framing.effectiveLongEdgePx}px
                              </span>
                            )}
                            {showFacingHints &&
                              (specimen.taxonomy.saddleFacing === "left" ||
                                specimen.taxonomy.saddleFacing === "right") && (
                                <span
                                  aria-hidden="true"
                                  className="no-print mono-meta absolute bottom-1 left-1 bg-[var(--bg-surface)]/85 px-1 text-[9px] leading-tight text-[var(--ink-primary)]"
                                >
                                  {specimen.taxonomy.saddleFacing === "right"
                                    ? "→"
                                    : "←"}
                                </span>
                              )}
                          </>
                        ) : (
                          <div className="flex h-full w-full items-center justify-center text-[10px] text-[var(--ink-muted)]">
                            {selectedSlot || selectedTrayId ? "Place" : "+"}
                          </div>
                        )}
                      </div>
                      {showCaptions && specimen && page.layout !== "4x4" && (
                        <span className="mono-meta mt-1 truncate text-[10px] text-[var(--ink-muted)]">
                          {formatNeighborhood(specimen)}
                        </span>
                      )}
                    </button>
                  );
                })}
              </div>
            )}
          </div>

          {/* Folio footer */}
          <div
            className={`mono-meta flex items-center text-[11px] text-[var(--ink-muted)] ${
              side === "verso" ? "justify-start" : "justify-end"
            }`}
          >
            {page.layout === "blank" ? "" : pageNum}
          </div>
        </div>
      </div>
    );
  };

  if (!plan) {
    return (
      <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-8 text-sm text-[var(--ink-muted)]">
        {isLoading || specimens.length === 0
          ? "Loading live archive plates..."
          : "Preparing book dummy..."}
      </div>
    );
  }

  const pageDelta = plan.pages.length - targetPages;

  return (
    <div className="space-y-6">
      {/* Generator & Rule Bar */}
      <section className="no-print space-y-4 border-y border-[var(--line-hairline)] py-4">
        <div className="index-grid">
          <IndexSelect
            label="Group by"
            value={grouping}
            onChange={(v) => setGrouping((v as BookGrouping) || "bagOrigin")}
            options={GROUPING_OPTIONS.map((o) => ({
              value: o.id,
              label: o.label,
            }))}
          />
          <IndexSelect
            label="Layout mix"
            value={preset}
            onChange={(v) => setPreset((v as DensityPreset) || "editorial100")}
            options={PRESET_OPTIONS.map((o) => ({
              value: o.id,
              label: o.label,
            }))}
          />
          <IndexSelect
            label="Target"
            value={String(targetPages)}
            onChange={(v) => setTargetPages(Number(v) || 100)}
            options={TARGET_PAGE_OPTIONS.map((o) => ({
              value: o.id,
              label: o.label,
            }))}
          />
          <IndexSelect
            label="Seat facing"
            value={facingAlignment}
            onChange={(v) =>
              setFacingAlignment((v as FacingAlignment) || "gutter")
            }
            options={FACING_ALIGNMENT_OPTIONS.map((o) => ({
              value: o.id,
              label: o.label,
            }))}
          />
          <IndexSelect
            label="Zoom / scale"
            value={scaleMatching}
            onChange={(v) =>
              setScaleMatching((v as ScaleMatching) || "cluster")
            }
            options={SCALE_MATCHING_OPTIONS.map((o) => ({
              value: o.id,
              label: o.label,
            }))}
          />
        </div>

        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="flex flex-wrap items-center gap-4">
            <button
              type="button"
              onClick={() => setSeparateNightSection((v) => !v)}
              aria-pressed={separateNightSection}
              className="toggle"
            >
              Group night shots
            </button>
            <button
              type="button"
              onClick={() => setIncludeSectionPages((v) => !v)}
              aria-pressed={includeSectionPages}
              className="toggle"
            >
              Section pages
            </button>
            <button
              type="button"
              onClick={() => setHighResOnly((v) => !v)}
              aria-pressed={highResOnly}
              className="toggle"
            >
              High-res only
            </button>
            <button
              type="button"
              onClick={() => setShowFacingHints((v) => !v)}
              aria-pressed={showFacingHints}
              className="toggle"
            >
              Facing arrows
            </button>
            <button
              type="button"
              onClick={() => setShowCaptions((v) => !v)}
              aria-pressed={showCaptions}
              className="toggle"
            >
              Captions
            </button>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={handleReflowBlanks}
              disabled={gridBlanksCount === 0}
              className="action disabled:opacity-40"
            >
              {gridBlanksCount > 0
                ? `Fill ${gridBlanksCount} blanks`
                : "No blanks"}
            </button>
            <button type="button" onClick={handleRegenerate} className="action">
              Generate dummy
            </button>
          </div>
        </div>
      </section>

      {/* Stats, View Switch, and Save/Export Bar */}
      <section className="no-print flex flex-wrap items-center justify-between gap-4">
        <div className="flex flex-wrap items-baseline gap-4">
          <div className="flex items-baseline gap-3">
            <button
              type="button"
              onClick={() => setViewMode("spreads")}
              aria-pressed={viewMode === "spreads"}
              className="choice"
            >
              Spreads
              <span className="choice-count">{spreads.length}</span>
            </button>
            <button
              type="button"
              onClick={() => setViewMode("flatplan")}
              aria-pressed={viewMode === "flatplan"}
              className="choice"
            >
              Flatplan
              <span className="choice-count">{plan.pages.length}p</span>
            </button>
          </div>

          <span className="mono-meta text-xs text-[var(--ink-muted)]">
            <strong className="text-[var(--ink-primary)]">
              {plan.pages.length} / {targetPages} pages
            </strong>
            {pageDelta > 0 ? ` (+${pageDelta} over)` : ""}
            {" · "}
            {placedIds.size} placed
            {unplacedSpecimens.length > 0
              ? ` · ${unplacedSpecimens.length} unplaced`
              : ""}
            {" · "}
            {layoutCounts["1x1"]}×1x1, {layoutCounts["2x2"]}×2x2,{" "}
            {layoutCounts["3x3"]}×3x3, {layoutCounts["4x4"]}×4x4
            {pinnedHeroSet.size > 0
              ? ` · ${pinnedHeroSet.size} pinned 1x1`
              : ""}
          </span>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            onClick={handleUndo}
            disabled={history.length === 0}
            className="text-action disabled:opacity-30"
          >
            Undo
          </button>
          <button
            type="button"
            onClick={() => setShowTray((v) => !v)}
            className="text-action"
          >
            {showTray
              ? "Hide tray"
              : `Unplaced (${unplacedSpecimens.length})`}
          </button>
          <button type="button" onClick={handleExportJson} className="action">
            Save JSON
          </button>
          <button
            type="button"
            onClick={() => fileInputRef.current?.click()}
            className="action"
          >
            Load JSON
          </button>
          <input
            ref={fileInputRef}
            type="file"
            accept="application/json"
            onChange={handleImportJson}
            className="hidden"
          />
          <button type="button" onClick={handleExportCsv} className="action">
            InDesign CSV
          </button>
          <button
            type="button"
            onClick={() => window.print()}
            className="action"
          >
            Print PDF
          </button>
          <form method="POST" action="/api/book-logout">
            <button type="submit" className="text-action">
              Lock
            </button>
          </form>
        </div>
      </section>

      {statusMessage && (
        <p className="no-print mono-meta text-xs text-[var(--ink-muted)]">
          {statusMessage}
        </p>
      )}

      {/* Spreads Editor View */}
      {viewMode === "spreads" && currentSpread && (
        <section className="no-print space-y-4">
          {/* Spread Navigation */}
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={() =>
                  setActiveSpreadIndex((i) => Math.max(0, i - 1))
                }
                disabled={activeSpreadIndex === 0}
                className="action disabled:opacity-30"
              >
                Previous
              </button>
              <button
                type="button"
                onClick={() =>
                  setActiveSpreadIndex((i) =>
                    Math.min(spreads.length - 1, i + 1)
                  )
                }
                disabled={activeSpreadIndex >= spreads.length - 1}
                className="action disabled:opacity-30"
              >
                Next
              </button>
              <span className="mono-meta ml-2 text-xs text-[var(--ink-muted)]">
                Spread {activeSpreadIndex + 1} of {spreads.length}
                {" · "}
                {currentSpread.leftPageIndex !== null &&
                currentSpread.rightPageIndex !== null
                  ? `pp. ${currentSpread.leftPageIndex + 1}-${currentSpread.rightPageIndex + 1}`
                  : currentSpread.rightPageIndex !== null
                    ? `p. ${currentSpread.rightPageIndex + 1} (cover / recto)`
                    : `p. ${(currentSpread.leftPageIndex ?? 0) + 1} (verso)`}
              </span>
            </div>

            <span className="mono-meta text-xs text-[var(--ink-muted)]">
              Swipe horizontally or use arrow keys to flip spreads. Click a plate to swap or promote.
            </span>
          </div>

          {/* Facing Pages Canvas (supports horizontal touch & trackpad swipe) */}
          <div
            onTouchStart={handleSpreadTouchStart}
            onTouchEnd={handleSpreadTouchEnd}
            onWheel={handleSpreadWheel}
            className="grid gap-4 lg:grid-cols-2 lg:gap-0"
          >
            {currentSpread.leftPageIndex !== null ? (
              renderPageCanvas(currentSpread.leftPageIndex, "verso")
            ) : (
              <div className="hidden flex-col justify-end lg:flex">
                <div className="flex aspect-[4/5] w-full items-center justify-center border border-dashed border-[var(--line-hairline)] bg-[var(--bg-paper)] text-xs text-[var(--ink-muted)]">
                  <span className="mono-meta uppercase tracking-widest">
                    Inside cover
                  </span>
                </div>
              </div>
            )}

            {currentSpread.rightPageIndex !== null ? (
              renderPageCanvas(currentSpread.rightPageIndex, "recto")
            ) : (
              <div className="flex flex-col justify-end">
                <div className="flex aspect-[4/5] w-full items-center justify-center border border-dashed border-[var(--line-hairline)] bg-[var(--bg-paper)] text-xs text-[var(--ink-muted)]">
                  <button
                    type="button"
                    onClick={() =>
                      handleInsertPage(plan.pages.length - 1, "2x2")
                    }
                    className="action"
                  >
                    + Add closing page
                  </button>
                </div>
              </div>
            )}
          </div>

          {/* Selected Plate Inspector Bar */}
          {selectedSpecimen && selectedSlot && (
            <div className="flex flex-wrap items-center justify-between gap-4 border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-3">
              <div className="flex items-center gap-3">
                <img
                  src={mediaUrlFor(selectedSpecimen.images.w800, mediaBaseUrl)}
                  alt={formatNeighborhood(selectedSpecimen)}
                  className="h-14 w-11 rounded-sm border border-[var(--line-hairline)] object-cover"
                />
                <div className="text-xs">
                  <p className="font-medium text-[var(--ink-primary)]">
                    {formatNeighborhood(selectedSpecimen)} (
                    {selectedSpecimen.capturedAt.slice(0, 10)})
                  </p>
                  <p className="mono-meta text-[11px] text-[var(--ink-muted)]">
                    {formatTaxonomySummary(selectedSpecimen, taxonomy) ||
                      "Untagged"}
                    {" · "}
                    {selectedSpecimen.framing.effectiveLongEdgePx}px
                    {selectedSpecimen.framing.belowResolutionFloor
                      ? " (below print floor)"
                      : ""}
                    {selectedSpecimen.taxonomy.saddleFacing
                      ? ` · facing ${selectedSpecimen.taxonomy.saddleFacing}`
                      : ""}
                    {" · "}
                    {formatScaleLabel(selectedSpecimen)}
                  </p>
                </div>
              </div>

              <div className="flex flex-wrap items-center gap-2">
                <button
                  type="button"
                  onClick={handlePromoteSelectedToHero}
                  className="action"
                >
                  Promote to 1x1
                </button>
                <button
                  type="button"
                  onClick={handleRemoveSelectedToTray}
                  className="action"
                >
                  Remove to tray
                </button>
                <button
                  type="button"
                  onClick={() => setSpecimenAsCover(selectedSpecimen.id)}
                  className="action"
                >
                  Set as cover
                </button>
                <a
                  href={`/specimen/${publicSpecimenKey(selectedSpecimen)}`}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="text-action"
                >
                  Open plate
                </a>
                <button
                  type="button"
                  onClick={() => setSelectedSlot(null)}
                  className="text-action"
                >
                  Done
                </button>
              </div>
            </div>
          )}

          {/* Spread Scrubber Strip */}
          <div className="flex gap-1 overflow-x-auto border-t border-[var(--line-hairline)] pt-3 pb-1">
            {spreads.map((sp) => {
              const active = sp.spreadIndex === activeSpreadIndex;
              const label =
                sp.leftPageIndex !== null && sp.rightPageIndex !== null
                  ? `${sp.leftPageIndex + 1}-${sp.rightPageIndex + 1}`
                  : sp.rightPageIndex !== null
                    ? `${sp.rightPageIndex + 1}`
                    : `${(sp.leftPageIndex ?? 0) + 1}`;
              return (
                <button
                  key={sp.spreadIndex}
                  type="button"
                  onClick={() => {
                    setActiveSpreadIndex(sp.spreadIndex);
                    setSelectedSlot(null);
                  }}
                  aria-pressed={active}
                  className={`mono-meta shrink-0 border px-2 py-1 text-[11px] transition-colors ${
                    active
                      ? "border-[var(--accent)] bg-[var(--bg-surface)] text-[var(--ink-primary)]"
                      : "border-[var(--line-hairline)] text-[var(--ink-muted)] hover:border-[var(--ink-muted)]"
                  }`}
                >
                  {label}
                </button>
              );
            })}
          </div>
        </section>
      )}

      {/* Flatplan Overview */}
      {viewMode === "flatplan" && (
        <section className="no-print grid grid-cols-2 gap-4 sm:grid-cols-3 lg:grid-cols-4 xl:grid-cols-5">
          {spreads.map((sp) => {
            const left =
              sp.leftPageIndex !== null ? plan.pages[sp.leftPageIndex] : null;
            const right =
              sp.rightPageIndex !== null ? plan.pages[sp.rightPageIndex] : null;

            const renderMiniPage = (
              page: BookPage | null,
              pageIdx: number | null
            ) => {
              if (!page || pageIdx === null) {
                return (
                  <div className="aspect-[4/5] w-full border border-dashed border-[var(--line-hairline)] bg-[var(--bg-paper)]" />
                );
              }
              return (
                <div className="flex aspect-[4/5] w-full flex-col justify-between border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-1.5">
                  {page.layout === "section" ||
                  page.layout === "essay" ||
                  page.layout === "process" ||
                  page.layout === "map" ||
                  page.layout === "stats" ||
                  page.layout === "distributions" ||
                  page.layout === "colophon" ? (
                    <div className="flex flex-1 flex-col items-center justify-center px-1 text-center">
                      <span className="line-clamp-2 text-[9px] font-semibold leading-tight text-[var(--ink-primary)]">
                        {page.title || page.layout}
                      </span>
                    </div>
                  ) : page.layout === "blank" ? (
                    <div className="flex flex-1 items-center justify-center text-[8px] text-[var(--ink-muted)]">
                      Blank
                    </div>
                  ) : (
                    <div
                      className={`grid flex-1 content-center gap-0.5 ${layoutGridClass(page.layout)}`}
                    >
                      {page.slots.map((id) => {
                        const s = specimenById.get(id);
                        return (
                          <div
                            key={id}
                            className="aspect-[4/5] w-full overflow-hidden bg-[var(--bg-paper)]"
                          >
                            {s && (
                              <img
                                src={mediaUrlFor(s.images.w800, mediaBaseUrl)}
                                alt=""
                                loading="lazy"
                                className="h-full w-full object-cover"
                              />
                            )}
                          </div>
                        );
                      })}
                    </div>
                  )}
                  <div className="mono-meta flex items-center justify-between pt-0.5 text-[8px] text-[var(--ink-muted)]">
                    <span>{pageIdx + 1}</span>
                    <span>{page.layout}</span>
                  </div>
                </div>
              );
            };

            return (
              <button
                key={sp.spreadIndex}
                type="button"
                onClick={() => {
                  setActiveSpreadIndex(sp.spreadIndex);
                  setViewMode("spreads");
                }}
                className="group space-y-1 text-left"
              >
                <div className="grid grid-cols-2 gap-0.5 transition-opacity group-hover:opacity-85">
                  {renderMiniPage(left, sp.leftPageIndex)}
                  {renderMiniPage(right, sp.rightPageIndex)}
                </div>
                <p className="mono-meta truncate text-[10px] text-[var(--ink-muted)]">
                  {right?.title || left?.title || `Spread ${sp.spreadIndex + 1}`}
                </p>
              </button>
            );
          })}
        </section>
      )}

      {/* Unplaced Plates Tray */}
      {showTray && (
        <section className="no-print space-y-3 border-t border-[var(--line-hairline)] pt-4">
          <div className="flex items-center justify-between">
            <h2 className="section-title">
              Unplaced plates ({unplacedSpecimens.length})
            </h2>
            {selectedTrayId && (
              <span className="mono-meta text-xs text-[var(--ink-primary)]">
                Click any slot on the spread above to place selected plate.
              </span>
            )}
          </div>
          {unplacedSpecimens.length === 0 ? (
            <p className="text-xs text-[var(--ink-muted)]">
              Every plate in the archive is placed in this book.
            </p>
          ) : (
            <div className="grid grid-cols-4 gap-2 sm:grid-cols-6 md:grid-cols-8 lg:grid-cols-10">
              {unplacedSpecimens.slice(0, 80).map((s) => {
                const active = selectedTrayId === s.id;
                return (
                  <button
                    key={s.id}
                    type="button"
                    onClick={() => {
                      setSelectedSlot(null);
                      setSelectedTrayId((prev) => (prev === s.id ? null : s.id));
                    }}
                    className={`overflow-hidden rounded-sm border bg-[var(--bg-surface)] text-left ${
                      active
                        ? "border-[var(--accent)] outline-2 outline-offset-1 outline-[var(--accent)]"
                        : "border-[var(--line-hairline)]"
                    }`}
                  >
                    <div className="aspect-[4/5] w-full bg-[var(--bg-paper)]">
                      <img
                        src={mediaUrlFor(s.images.w800, mediaBaseUrl)}
                        alt={formatNeighborhood(s)}
                        loading="lazy"
                        className="h-full w-full object-cover"
                      />
                    </div>
                  </button>
                );
              })}
            </div>
          )}
        </section>
      )}

      {/* Right-click context menu on plates */}
      {contextMenu && (() => {
        const menuSpecimen = specimenById.get(contextMenu.slot.specimenId);
        if (!menuSpecimen) return null;
        return (
          <div
            role="menu"
            style={{ left: contextMenu.x, top: contextMenu.y }}
            onClick={(e) => e.stopPropagation()}
            className="no-print fixed z-50 w-52 border border-[var(--line-hairline)] bg-[var(--bg-surface)] py-1 text-xs shadow-sm"
          >
            <div className="border-b border-[var(--line-hairline)] px-3 py-1.5">
              <p className="truncate font-medium text-[var(--ink-primary)]">
                {formatNeighborhood(menuSpecimen)}
              </p>
              <p className="mono-meta text-[10px] text-[var(--ink-muted)]">
                {menuSpecimen.capturedAt.slice(0, 10)} · {formatScaleLabel(menuSpecimen)}
              </p>
            </div>
            {pinnedHeroSet.has(menuSpecimen.id) ? (
              <button
                type="button"
                role="menuitem"
                onClick={() => unpinHero(menuSpecimen.id)}
                className="block w-full px-3 py-1.5 text-left text-[var(--ink-primary)] hover:bg-[var(--bg-paper)]"
              >
                Unpin 1x1 hero
              </button>
            ) : (
              <button
                type="button"
                role="menuitem"
                onClick={() => promoteSlotToHero(contextMenu.slot)}
                className="block w-full px-3 py-1.5 text-left text-[var(--ink-primary)] hover:bg-[var(--bg-paper)]"
              >
                Promote &amp; pin 1x1
              </button>
            )}
            {pinned2x2Set.has(menuSpecimen.id) ? (
              <button
                type="button"
                role="menuitem"
                onClick={() => unpin2x2(menuSpecimen.id)}
                className="block w-full px-3 py-1.5 text-left text-[var(--ink-primary)] hover:bg-[var(--bg-paper)]"
              >
                Unpin 2x2
              </button>
            ) : (
              <button
                type="button"
                role="menuitem"
                onClick={() => pinSlotTo2x2(contextMenu.slot)}
                className="block w-full px-3 py-1.5 text-left text-[var(--ink-primary)] hover:bg-[var(--bg-paper)]"
              >
                Pin to 2x2 group
              </button>
            )}
            <button
              type="button"
              role="menuitem"
              onClick={() => removeSlotToTray(contextMenu.slot)}
              className="block w-full px-3 py-1.5 text-left text-[var(--ink-primary)] hover:bg-[var(--bg-paper)]"
            >
              Remove to tray
            </button>
            <a
              role="menuitem"
              href={`/specimen/${publicSpecimenKey(menuSpecimen)}`}
              target="_blank"
              rel="noopener noreferrer"
              onClick={() => setContextMenu(null)}
              className="block w-full border-t border-[var(--line-hairline)] px-3 py-1.5 text-left text-[var(--ink-muted)] hover:bg-[var(--bg-paper)] hover:text-[var(--ink-primary)]"
            >
              Open plate
            </a>
          </div>
        );
      })()}

      {/* Print-only full book layout (hidden on screen, rendered for Cmd+P PDF proofs) */}
      <div className="hidden print:block">
        {plan.pages.map((page, index) => (
          <div
            key={`print-${page.id}`}
            className="book-print-page flex min-h-[95vh] flex-col justify-between p-8"
          >
            <div className="mono-meta flex justify-end text-[10px] uppercase tracking-widest text-[#6b6b6b]">
              <span>Dry Amsterdam</span>
            </div>
            <div className="my-4 flex flex-1 items-center justify-center">
              {page.layout === "essay" && methodVariantForSlotKey(page.slotKey) ? (
                <div className="h-full w-full">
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
                </div>
              ) : page.layout === "essay" ? (
                <div className="mx-auto max-w-md space-y-4 text-left">
                  <h2 className="text-xl font-semibold">{page.title}</h2>
                  {(page.body || "").split(/\n\n+/).map((para, pIdx) => (
                    <p key={pIdx} className="text-sm leading-relaxed">
                      {para}
                    </p>
                  ))}
                  {page.subtitle && (
                    <p className="mono-meta pt-2 text-xs text-[#6b6b6b]">
                      {page.subtitle}
                    </p>
                  )}
                </div>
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
                <div className="mt-auto w-full max-w-md space-y-2 text-left">
                  <p className="meta-label">{page.title || "Colophon"}</p>
                  <p className="mono-meta whitespace-pre-line text-xs leading-relaxed text-[#6b6b6b]">
                    {page.body}
                  </p>
                </div>
              ) : page.layout === "section" ? (
                <div className="text-center">
                  <h2 className="text-2xl font-semibold">{page.title}</h2>
                  {page.subtitle && (
                    <p className="mono-meta mt-2 text-xs text-[#6b6b6b]">
                      {page.subtitle}
                    </p>
                  )}
                </div>
              ) : page.layout === "blank" ? null : (
                <div
                  className={`grid w-full ${layoutGridClass(page.layout)} gap-3`}
                >
                  {page.slots.map((id) => {
                    const s = specimenById.get(id);
                    if (!s) return null;
                    return (
                      <div key={id} className="aspect-[4/5] w-full overflow-hidden">
                        <img
                          src={mediaUrlFor(
                            page.layout === "1x1"
                              ? s.images.w1600
                              : s.images.w800,
                            mediaBaseUrl
                          )}
                          alt={formatNeighborhood(s)}
                          className="h-full w-full object-cover"
                        />
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
            <div className="mono-meta text-right text-[10px] text-[#6b6b6b]">
              {page.layout === "blank" ? "" : index + 1}
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}
