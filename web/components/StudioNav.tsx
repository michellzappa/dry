"use client";

import Link from "next/link";

export type StudioTab = "book" | "cards" | "posts";

interface StudioNavProps {
  active: StudioTab;
}

const TABS: Array<{ id: StudioTab; href: string; label: string }> = [
  { id: "book", href: "/studio/book", label: "Book" },
  { id: "cards", href: "/studio/cards", label: "Cards & Grids" },
  { id: "posts", href: "/studio/posts", label: "Posts & Reels" },
];

export function StudioNav({ active }: StudioNavProps) {
  return (
    <nav
      aria-label="Studio sections"
      className="no-print flex flex-wrap items-center justify-between gap-3 border-b border-[var(--line-hairline)] pb-3"
    >
      <div className="flex flex-wrap items-center gap-1.5">
        <span className="meta-label mr-2">Studio</span>
        {TABS.map((tab) => {
          const isActive = tab.id === active;
          return (
            <Link
              key={tab.id}
              href={tab.href}
              aria-current={isActive ? "page" : undefined}
              className="choice"
              data-active={isActive ? "true" : "false"}
            >
              {tab.label}
            </Link>
          );
        })}
      </div>
      <Link href="/print" className="text-action text-xs">
        Live /print preview
      </Link>
    </nav>
  );
}
