"use client";

import { useEffect } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import {
  type Locale,
  getSiteCopy,
  getUiCopy,
  localeFromPathname,
  localizePath,
  stripLocalePrefix,
} from "@/lib/i18n";

export function SiteHeader() {
  const { bundle, ready } = useLiveArchive();
  const pathname = usePathname() || "/";
  const locale = localeFromPathname(pathname);
  const { path: barePath } = stripLocalePrefix(pathname);
  const siteCopy = getSiteCopy(locale);
  const ui = getUiCopy(locale);

  useEffect(() => {
    if (typeof document !== "undefined") {
      document.documentElement.lang = locale;
    }
  }, [locale]);

  const navLinkClass = (active: boolean) =>
    active
      ? "font-medium text-[var(--ink-primary)]"
      : "transition-colors hover:text-[var(--ink-primary)]";

  function handleLocaleSwitch(
    event: React.MouseEvent<HTMLAnchorElement>,
    target: Locale
  ) {
    if (typeof window === "undefined") return;
    const browserPath = window.location.pathname;
    if (browserPath !== pathname) {
      event.preventDefault();
      const nextUrl = localizePath(browserPath, target) + window.location.search;
      window.location.assign(nextUrl);
    }
  }

  const enHref = localizePath(barePath, "en");
  const nlHref = localizePath(barePath, "nl");

  return (
    <header className="border-b border-[var(--line-hairline)] bg-[var(--bg-paper)]">
      <div className="mx-auto flex max-w-6xl flex-wrap items-center justify-between gap-x-4 gap-y-2 px-5 py-4">
        <div className="flex min-w-0 items-baseline gap-3 sm:gap-4">
          <Link
            href={localizePath("/", locale)}
            className="text-lg font-semibold tracking-tight text-[var(--ink-primary)]"
          >
            {siteCopy.siteName}
          </Link>
          <span
            className={`mono-meta text-xs text-[var(--ink-muted)]${ready ? "" : " invisible"}`}
          >
            {ui.nav.platesCount(bundle.specimens.length)}
          </span>
        </div>

        <nav
          aria-label={ui.nav.primaryAria}
          className="flex items-center gap-4 text-sm text-[var(--ink-muted)] sm:gap-6"
        >
          <Link
            href={localizePath("/prints", locale)}
            className={navLinkClass(barePath === "/prints")}
          >
            {ui.nav.prints}
          </Link>
          <Link
            href={localizePath("/", locale)}
            className={navLinkClass(barePath === "/")}
          >
            {ui.nav.archive}
          </Link>
          <Link
            href={localizePath("/map", locale)}
            className={navLinkClass(barePath === "/map")}
          >
            {ui.nav.map}
          </Link>
          <Link
            href={localizePath("/print", locale)}
            className={navLinkClass(barePath === "/print")}
          >
            {locale === "nl" ? "Boek" : "Book"}
          </Link>
          <Link
            href={localizePath("/about", locale)}
            className={navLinkClass(barePath === "/about")}
          >
            {ui.nav.about}
          </Link>
          <span
            aria-label={ui.nav.languageSwitcherAria}
            className="mono-meta flex items-center gap-1.5 border-l border-[var(--line-hairline)] pl-3 text-xs sm:pl-4"
          >
            <Link
              href={enHref}
              hrefLang="en"
              lang="en"
              aria-current={locale === "en" ? "page" : undefined}
              onClick={(e) => handleLocaleSwitch(e, "en")}
              className={navLinkClass(locale === "en")}
            >
              EN
            </Link>
            <span aria-hidden="true" className="text-[var(--line-hairline)]">
              /
            </span>
            <Link
              href={nlHref}
              hrefLang="nl"
              lang="nl"
              aria-current={locale === "nl" ? "page" : undefined}
              onClick={(e) => handleLocaleSwitch(e, "nl")}
              className={navLinkClass(locale === "nl")}
            >
              NL
            </Link>
          </span>
        </nav>
      </div>
    </header>
  );
}
