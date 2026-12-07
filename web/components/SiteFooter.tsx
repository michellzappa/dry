"use client";

import Link from "next/link";
import { useLiveArchive } from "@/components/LiveArchiveProvider";

export function SiteFooter() {
  const { bundle } = useLiveArchive();
  const exportedDay = bundle.exportedAt.slice(0, 10);

  return (
    <footer className="border-t border-[var(--line-hairline)] bg-[var(--bg-paper)]">
      <div className="mx-auto flex max-w-6xl flex-wrap items-center justify-between gap-4 px-5 py-6 text-xs text-[var(--ink-muted)]">
        <p>
          Amsterdam bicycle saddle typology. Coordinates follow {bundle.gpsPolicy}{" "}
          policy.
        </p>
        <div className="mono-meta flex items-center gap-4">
          <span>Updated {exportedDay}</span>
          <Link
            href="/about"
            className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
          >
            Methodology
          </Link>
          <a
            href="/llms.txt"
            className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
          >
            llms.txt
          </a>
        </div>
      </div>
    </footer>
  );
}
