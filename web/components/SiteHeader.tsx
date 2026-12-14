"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import siteCopy from "@/lib/site-copy.json";

export function SiteHeader() {
  const { bundle } = useLiveArchive();
  const pathname = usePathname() || "/";

  const navLinkClass = (active: boolean) =>
    active
      ? "font-medium text-[var(--ink-primary)]"
      : "transition-colors hover:text-[var(--ink-primary)]";

  return (
    <header className="border-b border-[var(--line-hairline)] bg-[var(--bg-paper)]">
      <div className="mx-auto flex max-w-6xl flex-wrap items-center justify-between gap-x-4 gap-y-2 px-5 py-4">
        <div className="flex min-w-0 items-baseline gap-3 sm:gap-4">
          <Link
            href="/"
            className="text-lg font-semibold tracking-tight text-[var(--ink-primary)]"
          >
            {siteCopy.siteName}
          </Link>
          <span className="mono-meta text-xs text-[var(--ink-muted)]">
            {bundle.specimens.length} plates
          </span>
        </div>

        <nav
          aria-label="Primary"
          className="flex items-center gap-4 text-sm text-[var(--ink-muted)] sm:gap-6"
        >
          <Link href="/" className={navLinkClass(pathname === "/")}>
            Archive
          </Link>
          <Link href="/map" className={navLinkClass(pathname === "/map")}>
            Map
          </Link>
          <Link href="/print" className={navLinkClass(pathname === "/print")}>
            Print
          </Link>
          <Link href="/about" className={navLinkClass(pathname === "/about")}>
            About
          </Link>
        </nav>
      </div>
    </header>
  );
}
