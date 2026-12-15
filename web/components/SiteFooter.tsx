"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import { contactHref } from "@/lib/contact";
import { FEED_PATH } from "@/lib/feed";
import {
  getSiteCopy,
  getUiCopy,
  localeFromPathname,
  localizePath,
} from "@/lib/i18n";

export function SiteFooter() {
  const { bundle, ready } = useLiveArchive();
  const pathname = usePathname() || "/";
  const locale = localeFromPathname(pathname);
  const siteCopy = getSiteCopy(locale);
  const ui = getUiCopy(locale);
  const exportedDay = bundle.exportedAt.slice(0, 10);

  return (
    <footer className="border-t border-[var(--line-hairline)] bg-[var(--bg-paper)]">
      <div className="mx-auto flex max-w-6xl flex-wrap items-center justify-between gap-4 px-5 py-6 text-xs text-[var(--ink-muted)]">
        <p>{siteCopy.footerLine}</p>
        <div className="mono-meta flex flex-wrap items-center gap-x-4 gap-y-2">
          <span className={ready ? undefined : "invisible"}>{ui.footer.updated(exportedDay)}</span>
          <a
            href={siteCopy.authorUrl}
            className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
          >
            {siteCopy.authorName}
          </a>
          <a
            href={siteCopy.instagramUrl}
            target="_blank"
            rel="noopener noreferrer"
            className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
          >
            Instagram ({siteCopy.instagramHandle})
          </a>
          <a
            href={siteCopy.repoUrl}
            className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
          >
            GitHub
          </a>
          <Link
            href={localizePath("/about", locale)}
            className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
          >
            {ui.footer.about}
          </Link>
          <Link
            href={localizePath("/print", locale)}
            className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
          >
            {siteCopy.printWaitlist.link}
          </Link>
          <a
            href={contactHref()}
            className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
          >
            {siteCopy.contactLink}
          </a>
          <a
            href={FEED_PATH}
            className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
          >
            RSS
          </a>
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
