import type { Metadata } from "next";
import { StudioNav } from "@/components/StudioNav";
import { StudioPostsClient } from "@/components/StudioPostsClient";
import { loadTaxonomy } from "@/lib/archive";
import siteCopy from "@/lib/site-copy.json";

export const metadata: Metadata = {
  title: `Posts & Reels | Studio | ${siteCopy.siteName}`,
  description: "Generate 9:16 rapid-cut Reels directly in the browser from the live archive.",
  robots: { index: false, follow: false },
};

export default function StudioPostsPage() {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-6">
      <StudioNav active="posts" />
      <section className="no-print space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight sm:text-3xl">
          Posts &amp; Reels
        </h1>
        <p className="max-w-2xl text-sm leading-relaxed text-[var(--ink-muted)]">
          Render 9:16 (1080×1920) rapid-cut Reels from any bag, colour, or weather filter with an optional 3×3 finale wall and Swiss end card.
        </p>
      </section>
      <StudioPostsClient taxonomy={taxonomy} mediaBaseUrl={mediaBaseUrl} />
    </div>
  );
}
