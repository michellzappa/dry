import { Resvg } from "@resvg/resvg-js";
import jpeg from "jpeg-js";
import fs from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";
import satori from "satori";

const require = createRequire(import.meta.url);
const fontDir = path.join(
  path.dirname(require.resolve("@fontsource/inter/package.json")),
  "files"
);

const OG_WIDTH = 1200;
const OG_HEIGHT = 630;
const MAX_CARD_BYTES = 300_000;
const JPEG_QUALITIES = [82, 76, 70, 62];

const fonts = [
  { weight: 400, file: "inter-latin-400-normal.woff" },
  { weight: 600, file: "inter-latin-600-normal.woff" },
  { weight: 700, file: "inter-latin-700-normal.woff" },
].map(({ weight, file }) => ({
  name: "Inter",
  data: fs.readFileSync(path.join(fontDir, file)),
  weight,
  style: "normal",
}));

const h = (type, props, ...children) => ({
  type,
  props: {
    ...props,
    children:
      children.length === 0
        ? undefined
        : children.length === 1
          ? children[0]
          : children,
  },
});

function loadDataUri(filePath, mimeType) {
  if (!fs.existsSync(filePath)) return null;
  const b64 = fs.readFileSync(filePath).toString("base64");
  return `data:${mimeType};base64,${b64}`;
}

function pickHeadlineFontSize(headline) {
  if (headline.length <= 28) return 48;
  if (headline.length <= 48) return 40;
  if (headline.length <= 68) return 34;
  if (headline.length <= 92) return 28;
  throw new Error(`og-cards: headline is too long to fit cleanly (${headline.length} chars): "${headline}"`);
}

function fitDescription(description, headlineSize) {
  const clean = description.replace(/\s+/g, " ").trim();
  if (!clean) return "";
  const limit = headlineSize >= 34 ? 195 : 155;
  if (clean.length <= limit) return clean;
  const sentences = clean.split(/(?<=[.!?])\s+/).filter(Boolean);
  for (let i = sentences.length - 1; i >= 1; i--) {
    const candidate = sentences.slice(0, i).join(" ");
    if (candidate.length <= limit) return candidate;
  }
  return `${clean.slice(0, limit - 3).trimEnd()}...`;
}

function cardElement({ headline, description, routePath, illustrationDataUri, siteHost, siteName }) {
  const headlineSize = pickHeadlineFontSize(headline);
  const shownDescription = fitDescription(description, headlineSize);

  return h(
    "div",
    {
      style: {
        width: OG_WIDTH,
        height: OG_HEIGHT,
        boxSizing: "border-box",
        display: "flex",
        flexDirection: "row",
        alignItems: "center",
        justifyContent: "space-between",
        gap: 56,
        padding: "56px 64px",
        backgroundColor: "#fafafa",
        color: "#111111",
        fontFamily: "Inter",
      },
    },
    h(
      "div",
      {
        style: {
          width: 560,
          height: "100%",
          display: "flex",
          flexDirection: "column",
          justifyContent: "space-between",
        },
      },
      h(
        "div",
        { style: { fontSize: 28, fontWeight: 700, letterSpacing: "-0.02em" } },
        siteName
      ),
      h(
        "div",
        { style: { display: "flex", flexDirection: "column", gap: 16 } },
        h(
          "div",
          {
            style: {
              fontSize: headlineSize,
              fontWeight: 700,
              lineHeight: 1.08,
              letterSpacing: "-0.03em",
            },
          },
          headline
        ),
        shownDescription
          ? h(
              "div",
              { style: { fontSize: 20, lineHeight: 1.42, color: "#6b6b6b" } },
              shownDescription
            )
          : null
      ),
      h(
        "div",
        { style: { fontSize: 16, fontWeight: 600, color: "#6b6b6b" } },
        `${siteHost}${routePath}`
      )
    ),
    illustrationDataUri
      ? h("img", {
          src: illustrationDataUri,
          width: 460,
          height: 460,
        })
      : null
  );
}

const WALL = { columns: 6, rows: 3, gap: 6, textSize: 84 };

/** Fetch the plates listed in lib/share-wall.json from the live site. No photo lives in git. */
async function loadWallPhotos(webRoot, siteOrigin, count) {
  const listPath = path.join(webRoot, "lib", "share-wall.json");
  const { specimenIds } = JSON.parse(fs.readFileSync(listPath, "utf8"));

  const get = async (url) => {
    const response = await fetch(url, { headers: { "User-Agent": "dry-share-cards" } });
    if (!response.ok) throw new Error(`og-cards: ${url} returned ${response.status}`);
    return response;
  };

  const { specimens } = await (await get(`${siteOrigin}/api/specimens.json`)).json();
  const published = new Map(specimens.map((specimen) => [specimen.id, specimen]));
  // Ids past the first `count` are spares for plates that are no longer published.
  const chosen = specimenIds.filter((id) => published.has(id)).slice(0, count);
  if (chosen.length < count) {
    throw new Error(`og-cards: share wall needs ${count} published plates, found ${chosen.length}`);
  }

  return Promise.all(
    chosen.map(async (id) => {
      const response = await get(`${siteOrigin}/media/${published.get(id).images.w800}`);
      const bytes = Buffer.from(await response.arrayBuffer());
      return `data:image/jpeg;base64,${bytes.toString("base64")}`;
    })
  );
}

/** Home card: a wall of sightings with the address in the middle. */
async function wallElement({ webRoot, siteOrigin, siteHost }) {
  const { columns, rows, gap, textSize } = WALL;
  const cellWidth = (OG_WIDTH - gap * (columns - 1)) / columns;
  const cellHeight = (OG_HEIGHT - gap * (rows - 1)) / rows;
  const photoHeight = cellWidth * 1.25;
  const box = (column, row, span = 1) => ({
    position: "absolute",
    left: column * (cellWidth + gap),
    top: row * (cellHeight + gap),
    width: span * cellWidth + (span - 1) * gap,
    height: cellHeight,
    display: "flex",
  });

  // The address covers the inner cells of the middle row.
  const slots = [];
  for (let row = 0; row < rows; row++) {
    for (let column = 0; column < columns; column++) {
      if (row !== 1 || column === 0 || column === columns - 1) slots.push({ column, row });
    }
  }
  const photos = await loadWallPhotos(webRoot, siteOrigin, slots.length);

  return h(
    "div",
    {
      style: {
        width: OG_WIDTH,
        height: OG_HEIGHT,
        position: "relative",
        display: "flex",
        backgroundColor: "#fafafa",
        color: "#111111",
        fontFamily: "Inter",
      },
    },
    ...slots.map(({ column, row }, index) =>
      h(
        "div",
        { style: { ...box(column, row), overflow: "hidden" } },
        h("img", {
          src: photos[index],
          width: cellWidth,
          height: photoHeight,
          style: { position: "absolute", left: 0, top: (cellHeight - photoHeight) * 0.4 },
        })
      )
    ),
    h(
      "div",
      {
        style: {
          ...box(1, 1, columns - 2),
          alignItems: "center",
          justifyContent: "center",
          fontSize: textSize,
          fontWeight: 700,
          letterSpacing: "-0.045em",
        },
      },
      siteHost
    )
  );
}

export async function generateShareCards({ webRoot, outDir, siteOrigin, siteCopy }) {
  const ogDir = path.join(outDir, "og");
  fs.mkdirSync(ogDir, { recursive: true });

  const illustrationDataUri = loadDataUri(path.join(webRoot, "public", "og-icon.jpg"), "image/jpeg");
  const siteHost = new URL(siteOrigin).host;

  const routeConfigs = [
    {
      route: "/",
      outName: "index.jpg",
      htmlRel: "index.html",
      wall: true,
    },
    {
      route: "/map",
      outName: "map.jpg",
      htmlRel: "map.html",
      headline: siteCopy.map.ogHeadline,
      description: siteCopy.map.description,
    },
    {
      route: "/about",
      outName: "about.jpg",
      htmlRel: "about.html",
      headline: siteCopy.about.ogHeadline,
      description: siteCopy.about.description,
    },
  ];

  const generated = [];
  for (const config of routeConfigs) {
    const htmlPath = path.join(outDir, config.htmlRel);
    if (!fs.existsSync(htmlPath)) {
      throw new Error(`og-cards: missing exported HTML ${htmlPath}`);
    }

    const element = config.wall
      ? await wallElement({ webRoot, siteOrigin, siteHost })
      : cardElement({
          headline: config.headline,
          description: config.description,
          routePath: config.route,
          illustrationDataUri,
          siteHost,
          siteName: siteCopy.siteName,
        });

    const svg = await satori(
      element,
      {
        width: OG_WIDTH,
        height: OG_HEIGHT,
        fonts,
      }
    );

    const rendered = new Resvg(svg, {
      fitTo: { mode: "width", value: OG_WIDTH },
      background: "#fafafa",
    }).render();

    let jpegData = null;
    for (const quality of JPEG_QUALITIES) {
      const candidate = jpeg.encode(
        {
          data: rendered.pixels,
          width: rendered.width,
          height: rendered.height,
        },
        quality
      ).data;
      jpegData = candidate;
      if (candidate.byteLength <= MAX_CARD_BYTES) {
        break;
      }
    }

    if (!jpegData || jpegData.byteLength > MAX_CARD_BYTES) {
      throw new Error(
        `og-cards: ${config.outName} is ${jpegData?.byteLength || 0} bytes, above the ${MAX_CARD_BYTES} byte limit`
      );
    }

    const outPath = path.join(ogDir, config.outName);
    fs.writeFileSync(outPath, jpegData);
    generated.push({
      route: config.route,
      outPath,
      bytes: jpegData.byteLength,
    });
  }

  return generated;
}
