import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const webRoot = path.resolve(__dirname, "..");
const outDir = path.join(webRoot, "out");
const dataPath = path.join(webRoot, "data/specimens.json");
const taxonomyPath = path.join(webRoot, "data/taxonomy.json");

const siteOrigin = (process.env.SITE_URL || "https://dry.michellzappa.com").replace(/\/+$/, "");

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

function publicSpecimenKey(specimen) {
  const hex = String(specimen?.id || "")
    .toLowerCase()
    .replace(/[^a-f0-9]/g, "");
  return hex.length >= 8 ? hex.slice(0, 8) : String(specimen?.slug || "");
}

function formatNeighborhood(specimen) {
  if (specimen.location?.outsideAmsterdam) {
    return specimen.location.buurtName || "Outside Amsterdam";
  }
  const parts = [specimen.location?.wijkName, specimen.location?.buurtName].filter(
    (part) => typeof part === "string" && part.trim().length > 0
  );
  if (parts.length === 2 && parts[0] === parts[1]) {
    return parts[0];
  }
  if (parts.length > 0) {
    return parts.join(" / ");
  }
  return specimen.location?.stadsdeelName || "Amsterdam";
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

const orderedSpecimens = sortSpecimensNewest(specimens);
const publicRoutes = ["/", "/map", "/about", ...orderedSpecimens.map((s) => `/specimen/${publicSpecimenKey(s)}`)];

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

// Generate robots.txt (fallback; live Worker overrides dynamically from R2).
const robotsTxt = `User-agent: *\nAllow: /\nDisallow: /specimen/_empty\nDisallow: /api/\n\nSitemap: ${siteOrigin}/sitemap.xml\n# Agent index: ${siteOrigin}/llms.txt\n`;
fs.writeFileSync(path.join(outDir, "robots.txt"), robotsTxt);

// Generate Markdown twins
const indexMd = [
  "# Dry",
  "",
  "Photos of electric bikes in Amsterdam, like VanMoofs, with plastic bags over their saddles.",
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
  "# Dry: Amsterdam Map",
  "",
  "Mostly central Amsterdam, mapped from wherever I walk.",
  "",
  `Plates: ${specimens.length}`,
  "",
].join("\n");
fs.writeFileSync(path.join(outDir, "map.md"), mapMd);

const aboutMd = [
  "# About Dry",
  "",
  "Electric bikes in Amsterdam, like VanMoofs, cost a small fortune and still end up wearing ten-cent supermarket bags to stay dry. Dry collects every sighting I photograph across the city.",
  "",
  "Tagging hundreds of saddles by hand made no sense, so I trained a small vision model on my Mac instead. I label a small set of bags myself. From those examples, the model compares each new saddle visually, reads printed store text with OCR, and measures the bag color. Every time I correct a guess, it retrains locally and updates the site.",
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
  const md = [
    `# ${place} (${capturedDay})`,
    "",
    `- Captured: ${s.capturedAt}`,
    `- Neighborhood: ${[s.location.stadsdeelName, s.location.wijkName, s.location.buurtName].filter(Boolean).join(" / ") || "Outside Amsterdam"}`,
    `- Bike brand: ${labelFor(s.taxonomy.bikeBrand, taxonomy.bikeBrand)}`,
    `- Bag origin: ${labelFor(s.taxonomy.bagOrigin, taxonomy.bagOrigin)}`,
    `- Bag type: ${labelFor(s.taxonomy.bagType, taxonomy.bagType)}`,
    `- Bag color: ${labelFor(s.taxonomy.bagColor, taxonomy.bagColor)}`,
    `- Integrity: ${labelFor(s.taxonomy.integrity, taxonomy.integrity)}`,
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
  "# Dry",
  "",
  "> Photos of electric bikes in Amsterdam, like VanMoofs, with plastic bags over their saddles.",
  "",
  "## Pages",
  "",
  `- [Archive grid](${siteOrigin}/index.md): ${specimens.length} plates`,
  `- [Amsterdam map](${siteOrigin}/map.md): Central Amsterdam sightings`,
  `- [About](${siteOrigin}/about.md): Overview and counts`,
  "",
].join("\n");
fs.writeFileSync(path.join(outDir, "llms.txt"), llmsTxt);
fs.writeFileSync(path.join(outDir, "llms-full.txt"), fullDocs.join("\n"));

console.log(`postbuild ok: verified ${publicRoutes.length} routes, wrote sitemap.xml, robots.txt, twins, and llms.txt.`);
