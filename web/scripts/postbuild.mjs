import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { generateShareCards } from "./og-cards.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const webRoot = path.resolve(__dirname, "..");
const outDir = path.join(webRoot, "out");
const dataPath = path.join(webRoot, "data/specimens.json");
const taxonomyPath = path.join(webRoot, "data/taxonomy.json");
const siteCopyPath = path.join(webRoot, "lib/site-copy.json");
const siteCopyNlPath = path.join(webRoot, "lib/site-copy.nl.json");

const siteCopy = JSON.parse(fs.readFileSync(siteCopyPath, "utf8"));
const siteCopyNl = JSON.parse(fs.readFileSync(siteCopyNlPath, "utf8"));
const siteOrigin = (process.env.SITE_URL || siteCopy.siteUrl).replace(/\/+$/, "");

if (!fs.existsSync(outDir)) {
  console.error(`Missing Next.js export directory: ${outDir}`);
  process.exit(1);
}

const bundle = JSON.parse(fs.readFileSync(dataPath, "utf8"));
const taxonomy = JSON.parse(fs.readFileSync(taxonomyPath, "utf8"));
const specimens = bundle.specimens || [];

function labelFor(value, list) {
  if (!value) return "Unknown";
  const match = (list || []).find((item) => item.id.toLowerCase() === value.toLowerCase());
  return match ? match.label : value;
}

const TIME_OF_DAY_LABELS = {
  morning: "Morning",
  afternoon: "Afternoon",
  evening: "Evening",
  night: "Night",
};

const amsterdamHourFormatter = new Intl.DateTimeFormat("en-GB", {
  hour: "numeric",
  hour12: false,
  timeZone: "Europe/Amsterdam",
});

function timeOfDayFor(capturedAt) {
  const date = new Date(capturedAt);
  if (Number.isNaN(date.getTime())) return null;
  const hour = Number(amsterdamHourFormatter.format(date)) % 24;
  if (Number.isNaN(hour)) return null;
  if (hour >= 6 && hour < 12) return "morning";
  if (hour >= 12 && hour < 18) return "afternoon";
  if (hour >= 18 && hour < 22) return "evening";
  return "night";
}

function publicSpecimenKey(specimen) {
  const hex = String(specimen?.id || "")
    .toLowerCase()
    .replace(/[^a-f0-9]/g, "");
  return hex.length >= 8 ? hex.slice(0, 8) : String(specimen?.slug || "");
}

function formatNeighborhood(specimen) {
  if (specimen.location?.outsideAmsterdam) {
    return specimen.location.buurtName?.trim() || "Outside Amsterdam";
  }
  return (
    specimen.location?.wijkName?.trim() ||
    specimen.location?.buurtName?.trim() ||
    specimen.location?.stadsdeelName?.trim() ||
    "Amsterdam"
  );
}

function sortSpecimensNewest(list) {
  return [...(list || [])].sort((a, b) => {
    const byDate = String(b.capturedAt || "").localeCompare(String(a.capturedAt || ""));
    return byDate !== 0 ? byDate : String(a.id || "").localeCompare(String(b.id || ""));
  });
}

function formatTaxonomySummary(specimen) {
  const originRaw = String(specimen?.taxonomy?.bagOrigin || "").trim();
  const brandRaw = String(specimen?.taxonomy?.bikeBrand || "").trim();
  const parts = [];
  if (originRaw) {
    parts.push(labelFor(originRaw, taxonomy.bagOrigin));
  }
  if (brandRaw) {
    parts.push(labelFor(brandRaw, taxonomy.bikeBrand));
  }
  return parts.length > 0 ? parts.join(" | ") : null;
}

function findExportedHTML(route) {
  const clean = route === "/" ? "" : route.replace(/^\/+/, "");
  const candidates =
    route === "/"
      ? [path.join(outDir, "index.html")]
      : [path.join(outDir, `${clean}.html`), path.join(outDir, clean, "index.html")];
  return candidates.find((p) => fs.existsSync(p)) || null;
}

function stripTags(html) {
  return html
    .replace(/<script[\s\S]*?<\/script>/gi, " ")
    .replace(/<style[\s\S]*?<\/style>/gi, " ")
    .replace(/<[^>]+>/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function buildPageJsonLd(route) {
  const isNl = route === "/nl" || route.startsWith("/nl/");
  const copy = isNl ? siteCopyNl : siteCopy;
  const bareRoute = route === "/nl" ? "/" : isNl ? route.slice(3) : route;
  const url = `${siteOrigin}${route === "/" ? "/" : route}`;
  const creator = {
    "@type": "Person",
    name: copy.authorName,
    url: copy.authorUrl,
  };

  if (bareRoute === "/") {
    return {
      "@context": "https://schema.org",
      "@type": "CollectionPage",
      inLanguage: isNl ? "nl" : "en",
      name: copy.home.title,
      description: copy.home.description,
      url,
      creator,
      isPartOf: {
        "@type": "WebSite",
        name: copy.siteName,
        url: `${siteOrigin}${isNl ? "/nl" : "/"}`,
      },
    };
  }

  const label =
    bareRoute === "/map"
      ? copy.map.heading
      : bareRoute === "/print"
        ? copy.printWaitlist.heading
        : copy.about.heading;
  const name =
    bareRoute === "/map"
      ? copy.map.title
      : bareRoute === "/print"
        ? `${copy.printWaitlist.heading} | ${copy.siteName}`
        : copy.about.title;
  const description =
    bareRoute === "/map"
      ? copy.map.description
      : bareRoute === "/print"
        ? copy.printWaitlist.body
        : copy.about.description;

  return {
    "@context": "https://schema.org",
    "@graph": [
      {
        "@type": "CollectionPage",
        inLanguage: isNl ? "nl" : "en",
        name,
        description,
        url,
        creator,
      },
      {
        "@type": "BreadcrumbList",
        itemListElement: [
          {
            "@type": "ListItem",
            position: 1,
            name: isNl ? "Archief" : "Archive",
            item: `${siteOrigin}${isNl ? "/nl" : "/"}`,
          },
          {
            "@type": "ListItem",
            position: 2,
            name: label,
            item: url,
          },
        ],
      },
    ],
  };
}

function ensureHeadMetadata(htmlPath, route) {
  const isNl = route === "/nl" || route.startsWith("/nl/");
  const twinPath = route === "/" ? "/index.md" : `${route}.md`;
  let html = fs.readFileSync(htmlPath, "utf8");
  if (isNl) {
    html = html.replace(/<html\s+lang="en"/i, '<html lang="nl"');
  }
  const twinTag = `<link rel="alternate" type="text/markdown" href="${twinPath}">`;

  html = html.replace(/<link[^>]*type=["']text\/markdown["'][^>]*>/gi, "");
  html = html.replace(/<script\b[^>]*data-dry-jsonld=["']1["'][^>]*>[\s\S]*?<\/script>/gi, "");

  const jsonLd = JSON.stringify(buildPageJsonLd(route)).replace(/</g, "\\u003c");
  const ldScript = `<script type="application/ld+json" data-dry-jsonld="1">${jsonLd}</script>`;

  html = html.replace("</head>", `${twinTag}${ldScript}</head>`);
  fs.writeFileSync(htmlPath, html);
}

const orderedSpecimens = sortSpecimensNewest(specimens);
const topRoutes = [
  "/",
  "/map",
  "/about",
  "/print",
  "/nl",
  "/nl/map",
  "/nl/about",
  "/nl/print",
];
const publicRoutes = [
  ...topRoutes,
  ...orderedSpecimens.map((s) => `/specimen/${publicSpecimenKey(s)}`),
];

// Generate 1200x630 share cards for exported static pages before verifying head tags.
const cards = await generateShareCards({ webRoot, outDir, siteOrigin, siteCopy });

for (const route of topRoutes) {
  const htmlPath = findExportedHTML(route);
  if (!htmlPath) {
    console.error(`Missing exported HTML file for route: ${route}`);
    process.exit(1);
  }
  ensureHeadMetadata(htmlPath, route);
}

// Also set <html lang="nl"> on /nl/print static export.
const nlPrintHtmlPath = findExportedHTML("/nl/print");
if (nlPrintHtmlPath) {
  const nlPrintHtml = fs
    .readFileSync(nlPrintHtmlPath, "utf8")
    .replace(/<html\s+lang="en"/i, '<html lang="nl"');
  fs.writeFileSync(nlPrintHtmlPath, nlPrintHtml);
}

const requiredMetaPatterns = [
  /<link\s+rel=["']canonical["'][^>]*>/i,
  /property=["']og:title["']/i,
  /property=["']og:description["']/i,
  /property=["']og:url["']/i,
  /property=["']og:image["']/i,
  /property=["']og:image:width["']/i,
  /property=["']og:image:height["']/i,
  /property=["']og:image:alt["']/i,
  /name=["']twitter:card["']/i,
  /src=["']\/api\/script\.js["']/i,
];

for (const route of publicRoutes) {
  const htmlPath = findExportedHTML(route);
  if (!htmlPath) {
    console.error(`Missing exported HTML file for route: ${route}`);
    process.exit(1);
  }
  const html = fs.readFileSync(htmlPath, "utf8");
  const mainMatch = html.match(/<main[^>]*>([\s\S]*?)<\/main>/i);
  if (!mainMatch) {
    console.error(`Missing <main> element in ${htmlPath}`);
    process.exit(1);
  }
  const renderedMainText = stripTags(mainMatch[1]);
  if (/[—–]/.test(renderedMainText)) {
    console.error(`Disallowed em or en dash found inside <main> of ${htmlPath}`);
    process.exit(1);
  }

  if (topRoutes.includes(route)) {
    const twinPath = route === "/" ? "/index.md" : `${route}.md`;
    if (!html.includes(`<link rel="alternate" type="text/markdown" href="${twinPath}">`)) {
      console.error(`Missing exact Markdown twin link in ${htmlPath}`);
      process.exit(1);
    }
    for (const pattern of requiredMetaPatterns) {
      if (!pattern.test(html)) {
        console.error(`Missing required SEO/OG/analytics tag (${pattern}) in ${htmlPath}`);
        process.exit(1);
      }
    }
    const ldMatch = html.match(/<script\s+type=["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script>/i);
    if (!ldMatch) {
      console.error(`Missing JSON-LD block in ${htmlPath}`);
      process.exit(1);
    }
    const parsedLd = JSON.parse(ldMatch[1]);
    if (!parsedLd["@context"] || (!parsedLd["@type"] && !Array.isArray(parsedLd["@graph"]))) {
      console.error(`Invalid JSON-LD structure in ${htmlPath}`);
      process.exit(1);
    }
  }
}

// Generate sitemap.xml
const sitemapEntries = publicRoutes
  .map((route) => {
    const loc = `${siteOrigin}${route === "/" ? "/" : route}`;
    return `  <url>\n    <loc>${loc}</loc>\n  </url>`;
  })
  .join("\n");

const sitemapXml = `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${sitemapEntries}\n</urlset>\n`;
fs.writeFileSync(path.join(outDir, "sitemap.xml"), sitemapXml);

// Extract built stylesheet hrefs from out/index.html for Worker SSR routes (/specimen/:slug).
const indexHtml = fs.readFileSync(path.join(outDir, "index.html"), "utf8");
const stylesheets = [];
const linkTagRegex = /<link\b[^>]*>/gi;
for (const tag of indexHtml.match(linkTagRegex) || []) {
  if (!/rel=["']stylesheet["']/i.test(tag)) continue;
  const hrefMatch = tag.match(/href=["']([^"']+)["']/i);
  if (hrefMatch && hrefMatch[1] && !stylesheets.includes(hrefMatch[1])) {
    stylesheets.push(hrefMatch[1]);
  }
}
fs.writeFileSync(
  path.join(outDir, "_shell-assets.json"),
  JSON.stringify({ stylesheets, siteOrigin }, null, 2) + "\n"
);
fs.copyFileSync(taxonomyPath, path.join(outDir, "_taxonomy.json"));

fs.mkdirSync(path.join(outDir, "data"), { recursive: true });
fs.copyFileSync(
  path.join(webRoot, "data/amsterdam-buurten.json"),
  path.join(outDir, "data/amsterdam-buurten.json")
);
const weatherSrc = path.join(webRoot, "data/amsterdam-weather.json");
if (fs.existsSync(weatherSrc)) {
  fs.copyFileSync(weatherSrc, path.join(outDir, "data/amsterdam-weather.json"));
  fs.copyFileSync(weatherSrc, path.join(outDir, "_weather.json"));
}

// Generate robots.txt (fallback; live Worker overrides dynamically from R2).
const robotsTxt = `User-agent: *\nAllow: /\nDisallow: /specimen/_empty\nDisallow: /api/\n\nSitemap: ${siteOrigin}/sitemap.xml\n# Agent index: ${siteOrigin}/llms.txt\n`;
fs.writeFileSync(path.join(outDir, "robots.txt"), robotsTxt);

// Generate Markdown twins
const indexMd = [
  `# ${siteCopy.siteName}`,
  "",
  siteCopy.home.intro,
  "",
  `Total plates: ${specimens.length}`,
  "",
  ...orderedSpecimens.slice(0, 50).map((s) => {
    const place = formatNeighborhood(s);
    const capturedDay = String(s.capturedAt || "").slice(0, 10);
    const key = publicSpecimenKey(s);
    const summary = formatTaxonomySummary(s);
    return `- [${place} (${capturedDay})](${siteOrigin}/specimen/${key}.md)${summary ? `: ${summary}` : ""}`;
  }),
  "",
].join("\n");
fs.writeFileSync(path.join(outDir, "index.md"), indexMd);

const mapMd = [
  `# ${siteCopy.siteName}: ${siteCopy.map.heading}`,
  "",
  siteCopy.map.intro,
  "",
  `Plates: ${specimens.length}`,
  "",
].join("\n");
fs.writeFileSync(path.join(outDir, "map.md"), mapMd);

const aboutMd = [
  `# ${siteCopy.about.heading}`,
  "",
  siteCopy.about.lead,
  "",
  siteCopy.about.system,
  "",
  `[${siteCopy.about.storyLink}](${siteCopy.about.storyUrl})`,
  "",
  `Plates: ${specimens.length}`,
  "",
].join("\n");
fs.writeFileSync(path.join(outDir, "about.md"), aboutMd);

const specimenTwinDir = path.join(outDir, "specimen");
if (specimens.length > 0) {
  fs.mkdirSync(specimenTwinDir, { recursive: true });
}

const fullDocs = [indexMd, "---", mapMd, "---", aboutMd];

for (const s of orderedSpecimens) {
  const key = publicSpecimenKey(s);
  const place = formatNeighborhood(s);
  const capturedDay = String(s.capturedAt || "").slice(0, 10);
  const timeBucket = timeOfDayFor(s.capturedAt);
  const md = [
    `# ${place} (${capturedDay})`,
    "",
    `- Captured: ${s.capturedAt}`,
    timeBucket ? `- Time of day: ${TIME_OF_DAY_LABELS[timeBucket]}` : null,
    `- Neighborhood: ${[s.location.stadsdeelName, s.location.wijkName, s.location.buurtName].filter(Boolean).join(" / ") || "Outside Amsterdam"}`,
    `- Bike brand: ${labelFor(s.taxonomy.bikeBrand, taxonomy.bikeBrand)}`,
    `- Bag origin: ${labelFor(s.taxonomy.bagOrigin, taxonomy.bagOrigin)}`,
    `- Bag type: ${labelFor(s.taxonomy.bagType, taxonomy.bagType)}`,
    `- Bag color: ${labelFor(s.taxonomy.bagColor, taxonomy.bagColor)}`,
    `- Integrity: ${labelFor(s.taxonomy.integrity, taxonomy.integrity)}`,
    s.taxonomy.bikeState
      ? `- Bike state: ${labelFor(s.taxonomy.bikeState, taxonomy.bikeState)}`
      : null,
    s.taxonomy.saddleFacing
      ? `- Facing: ${labelFor(s.taxonomy.saddleFacing, taxonomy.saddleFacing)}`
      : null,
    `- Camera profile: ${labelFor(s.camera.profile, taxonomy.cameraProfile)}`,
    s.notes ? `- Notes: ${s.notes}` : null,
    "",
  ]
    .filter((line) => line !== null)
    .join("\n");

  fs.writeFileSync(path.join(specimenTwinDir, `${key}.md`), md);
  fullDocs.push("---", md);
}

const llmsTxt = [
  `# ${siteCopy.siteName}`,
  "",
  `> ${siteCopy.home.description}`,
  "",
  "## Pages",
  "",
  `- [Archive grid](${siteOrigin}/index.md): ${specimens.length} plates`,
  `- [Amsterdam map](${siteOrigin}/map.md): ${siteCopy.map.description}`,
  `- [About](${siteOrigin}/about.md): ${siteCopy.about.description}`,
  `- [RSS feed](${siteOrigin}/feed.xml): the newest sightings`,
  "",
].join("\n");
fs.writeFileSync(path.join(outDir, "llms.txt"), llmsTxt);
fs.writeFileSync(path.join(outDir, "llms-full.txt"), fullDocs.join("\n"));

console.log(
  `postbuild ok: verified ${publicRoutes.length} routes, rendered ${cards.length} share cards, wrote sitemap.xml, robots.txt, twins, and llms.txt.`
);
