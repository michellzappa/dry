"use client";

import Link from "next/link";
import { useEffect, useMemo, useState } from "react";
import { BookPreviewClient } from "@/components/BookPreviewClient";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import {
  type BookPlan,
  exportInDesignCsv,
  generateBookPlan,
  parseBookPlanJson,
} from "@/lib/book-planner";
import type { BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";

interface StudioBookClientProps {
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
}

export function StudioBookClient({
  taxonomy,
  mediaBaseUrl,
}: StudioBookClientProps) {
  const { bundle } = useLiveArchive();
  const specimens = bundle.specimens;
  const [savedPlan, setSavedPlan] = useState<BookPlan | null>(null);
  const [status, setStatus] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    fetch("/api/book-preview.json")
      .then((res) => (res.ok ? res.json() : null))
      .then((payload: { exists?: boolean; plan?: unknown } | null) => {
        if (!active) return;
        if (payload?.exists && payload.plan) {
          const parsed = parseBookPlanJson(JSON.stringify(payload.plan));
          if (parsed) setSavedPlan(parsed);
        }
      })
      .catch(() => {});
    return () => {
      active = false;
    };
  }, []);

  const plan = useMemo<BookPlan | null>(() => {
    if (specimens.length === 0) return null;
    return generateBookPlan(specimens, taxonomy, {
      targetPages: savedPlan?.targetPages ?? 100,
      grouping: savedPlan?.grouping ?? "bagOrigin",
      preset: savedPlan?.preset ?? "editorial100",
      highResOnly: false,
      facingAlignment: savedPlan?.facingAlignment ?? "gutter",
      scaleMatching: savedPlan?.scaleMatching ?? "cluster",
      separateNightSection: savedPlan?.separateNightSection ?? true,
      includeSectionPages: false,
      coverSpecimenId: savedPlan?.coverSpecimenId ?? null,
      pinnedHeroIds: savedPlan?.pinnedHeroIds ?? [],
      pinned2x2Ids: savedPlan?.pinned2x2Ids ?? [],
      excludedIds: savedPlan?.excludedIds ?? [],
      customTexts: savedPlan?.customTexts,
    });
  }, [specimens, taxonomy, savedPlan]);

  const specimenById = useMemo(() => {
    const map = new Map<string, BundleSpecimen>();
    for (const s of specimens) map.set(s.id, s);
    return map;
  }, [specimens]);

  const handleDownloadCsv = () => {
    if (!plan) return;
    const csv = exportInDesignCsv(plan, specimenById, taxonomy);
    const blob = new Blob([csv], { type: "text/csv;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = "dry-amsterdam-vol1-indesign.csv";
    a.click();
    URL.revokeObjectURL(url);
    setStatus("Downloaded InDesign CSV.");
  };

  const handleDownloadJson = () => {
    if (!plan) return;
    const blob = new Blob([JSON.stringify(plan, null, 2)], {
      type: "application/json;charset=utf-8",
    });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = "dry-amsterdam-vol1-plan.json";
    a.click();
    URL.revokeObjectURL(url);
    setStatus("Downloaded book plan JSON.");
  };

  return (
    <div className="space-y-6">
      <div className="no-print flex flex-wrap items-center justify-between gap-3 border border-[var(--line-hairline)] bg-[var(--bg-paper)] p-3">
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            className="action"
            disabled={!plan}
            onClick={handleDownloadCsv}
          >
            Export InDesign CSV
          </button>
          <button
            type="button"
            className="choice"
            disabled={!plan}
            onClick={handleDownloadJson}
          >
            Export JSON
          </button>
          <Link href="/book" className="text-action ml-2 text-xs">
            Manual editor
          </Link>
        </div>

        <div className="mono-meta flex items-center gap-3 text-xs text-[var(--ink-muted)]">
          {status && <span>{status}</span>}
          {plan && (
            <span>
              {plan.pages.length} pages · {specimens.length} sightings
            </span>
          )}
        </div>
      </div>

      <BookPreviewClient
        taxonomy={taxonomy}
        mediaBaseUrl={mediaBaseUrl}
        locale="en"
      />
    </div>
  );
}
