"use client";

import Link from "next/link";
import { useLiveArchive } from "@/components/LiveArchiveProvider";

export function SiteHeader() {
  const { bundle } = useLiveArchive();

  return (
    <header className="border-b border-[var(--line-hairline)] bg-[var(--bg-paper)]">
      <div className="mx-auto flex max-w-6xl items-center justify-between px-5 py-4">
        <div className="flex items-baseline gap-4">
          <Link
            href="/"
            className="text-lg font-semibold tracking-tight text-[var(--ink-primary)]"
          >
            Dry
          </Link>
          <span className="mono-meta text-xs text-[var(--ink-muted)]">
            {bundle.specimens.length} plates
          </span>
        </div>

        <nav
          aria-label="Primary"
          className="flex items-center gap-6 text-sm text-[var(--ink-muted)]"
        >
          <Link
            href="/"
            className="transition-colors hover:text-[var(--ink-primary)]"
          >
            Archive
          </Link>
          <Link
            href="/map"
            className="transition-colors hover:text-[var(--ink-primary)]"
          >
            Map
          </Link>
          <Link
            href="/about"
            className="transition-colors hover:text-[var(--ink-primary)]"
          >
            About
          </Link>
        </nav>
      </div>
    </header>
  );
}
