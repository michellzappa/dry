"use client";

import Link from "next/link";

export type StudioTab = "book" | "cards" | "posts" | "prints" | "reels";

interface StudioNavProps {
  active: StudioTab;
}

const TABS: Array<{ id: StudioTab; href: string; label: string }> = [
  { id: "book", href: "/studio/book", label: "Book" },
  { id: "cards", href: "/studio/cards", label: "Postcards" },
  { id: "posts", href: "/studio/posts", label: "IG Posts" },
  { id: "prints", href: "/studio/prints", label: "Prints" },
  { id: "reels", href: "/studio/reels", label: "Reels" },
];

export function StudioNav({ active }: StudioNavProps) {
  return (
    <nav
      aria-label="Studio sections"
      data-studio
      className="no-print flex flex-wrap items-center justify-between gap-3 border-b border-[var(--line-hairline)] pb-4"
    >
      <div className="flex flex-wrap items-center gap-2">
        <span className="meta-label mr-1">Studio</span>
        <div
          role="tablist"
          className="inline-flex overflow-hidden rounded-sm border border-[var(--line-hairline)] bg-[var(--bg-paper)] p-0.5"
        >
          {TABS.map((tab) => {
            const isActive = tab.id === active;
            return (
              <Link
                key={tab.id}
                href={tab.href}
                role="tab"
                aria-selected={isActive}
                aria-current={isActive ? "page" : undefined}
                className={`rounded-[2px] px-3.5 py-1.5 text-xs font-medium transition-colors ${
                  isActive
                    ? "bg-[var(--ink-primary)] text-[var(--bg-surface)]"
                    : "text-[var(--ink-muted)] hover:bg-[var(--bg-surface)] hover:text-[var(--ink-primary)]"
                }`}
              >
                {tab.label}
              </Link>
            );
          })}
        </div>
      </div>

      <Link
        href="/print"
        className="rounded-sm border border-[var(--line-hairline)] px-3 py-1.5 text-xs font-medium text-[var(--ink-primary)] transition-colors hover:bg-[var(--bg-paper)]"
      >
        Public /print preview ↗
      </Link>
    </nav>
  );
}
