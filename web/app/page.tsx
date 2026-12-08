import type { Metadata } from "next";
import { ArchiveGridClient } from "@/components/ArchiveGridClient";
import { loadTaxonomy } from "@/lib/archive";

const TITLE = "Dry | Covered electric bike saddles in Amsterdam";
const DESCRIPTION =
  "Electric bikes parked around Amsterdam with plastic supermarket bags pulled over their saddles.";

export const metadata: Metadata = {
  title: TITLE,
  description: DESCRIPTION,
  alternates: {
    canonical: "/",
  },
  openGraph: {
    type: "website",
    siteName: "Dry",
    title: TITLE,
    description: DESCRIPTION,
    url: "/",
    images: [
      {
        url: "/og/index.jpg",
        width: 1200,
        height: 630,
        alt: "Dry: Electric bikes in Amsterdam with plastic bags over their saddles",
      },
    ],
  },
  twitter: {
    card: "summary_large_image",
    title: TITLE,
    description: DESCRIPTION,
    images: ["/og/index.jpg"],
  },
};

export default function ArchivePage() {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";

  return (
    <div className="space-y-6">
      <section className="space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight">
          Covered electric bike saddles
        </h1>
        <p className="max-w-2xl text-sm text-[var(--ink-muted)]">
          Electric bikes parked around Amsterdam with plastic supermarket bags
          pulled over their saddles.
        </p>
      </section>

      <ArchiveGridClient taxonomy={taxonomy} mediaBaseUrl={mediaBaseUrl} />
    </div>
  );
}
