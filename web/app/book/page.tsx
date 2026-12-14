import type { Metadata } from "next";
import { BookEditorClient } from "@/components/BookEditorClient";
import { StudioNav } from "@/components/StudioNav";
import { loadTaxonomy } from "@/lib/archive";
import siteCopy from "@/lib/site-copy.json";

export const metadata: Metadata = {
  title: `Book editor | ${siteCopy.siteName}`,
  description: "Unlisted book sequence and spread layout editor.",
  robots: {
    index: false,
    follow: false,
  },
};

export default function BookEditorPage() {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-6">
      <StudioNav active="book" />
      <section className="no-print space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight sm:text-3xl">
          Book editor
        </h1>
        <p className="max-w-2xl text-sm leading-relaxed text-[var(--ink-muted)]">
          Sequence plates into a 100-page dummy, test full-page and grid spreads, and export the final layout for InDesign.
        </p>
      </section>

      <BookEditorClient taxonomy={taxonomy} mediaBaseUrl={mediaBaseUrl} />
    </div>
  );
}
