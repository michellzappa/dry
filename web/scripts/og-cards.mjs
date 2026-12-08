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
const JPEG_QUALITY = 82;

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

function decodeEntities(text) {
  return text
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'");
}

function readPageMeta(htmlPath) {
  const html = fs.readFileSync(htmlPath, "utf8");
  const ogTitle =
    html.match(/<meta\s+(?:[^>]*?\s+)?property=["']og:title["'][^>]*?content=["']([^"']*)["']/i)?.[1] ||
    html.match(/<meta\s+(?:[^>]*?\s+)?content=["']([^"']*)["'][^>]*?property=["']og:title["']/i)?.[1] ||
    html.match(/<title>([^<]*)<\/title>/i)?.[1] ||
    "Dry";
  const ogDesc =
    html.match(/<meta\s+(?:[^>]*?\s+)?property=["']og:description["'][^>]*?content=["']([^"']*)["']/i)?.[1] ||
    html.match(/<meta\s+(?:[^>]*?\s+)?content=["']([^"']*)["'][^>]*?property=["']og:description["']/i)?.[1] ||
    html.match(/<meta\s+(?:[^>]*?\s+)?name=["']description["'][^>]*?content=["']([^"']*)["']/i)?.[1] ||
    "";

  return {
    title: decodeEntities(ogTitle.trim()),
    description: decodeEntities(ogDesc.trim()),
  };
}

function pickTitleFontSize(title) {
  if (title.length <= 24) return 68;
  if (title.length <= 42) return 56;
  if (title.length <= 68) return 46;
  if (title.length <= 96) return 38;
  throw new Error(`og-cards: title is too long to fit cleanly (${title.length} chars): "${title}"`);
}

function fitDescription(description, titleFontSize) {
  const clean = description.replace(/\s+/g, " ").trim();
  if (!clean) return "";
  const limit = titleFontSize >= 56 ? 118 : 96;
  if (clean.length <= limit) return clean;
  const sentences = clean.split(/(?<=[.!?])\s+/).filter(Boolean);
  for (let i = sentences.length - 1; i >= 1; i--) {
    const candidate = sentences.slice(0, i).join(" ");
    if (candidate.length <= limit) return candidate;
  }
  return "";
}

function cardElement({ title, description, routePath, sectionLabel, iconDataUri, siteHost }) {
  const titleSize = pickTitleFontSize(title);
  const shownDescription = fitDescription(description, titleSize);

  return h(
    "div",
    {
      style: {
        width: OG_WIDTH,
        height: OG_HEIGHT,
        boxSizing: "border-box",
        display: "flex",
        flexDirection: "column",
        justifyContent: "space-between",
        padding: "64px 72px",
        backgroundColor: "#f6f5f1",
        color: "#181816",
        fontFamily: "Inter",
        border: "1px solid #e3e1d9",
      },
    },
    h(
      "div",
      {
        style: {
          display: "flex",
          alignItems: "center",
          justifyContent: "space-between",
        },
      },
      h(
        "div",
        {
          style: {
            display: "flex",
            alignItems: "center",
            gap: 18,
          },
        },
        iconDataUri
          ? h("img", {
              src: iconDataUri,
              width: 56,
              height: 56,
              style: {
                borderRadius: 12,
                border: "1px solid #e3e1d9",
              },
            })
          : null,
        h(
          "div",
          {
            style: {
              fontSize: 32,
              fontWeight: 700,
              letterSpacing: "-0.02em",
            },
          },
          "Dry"
        )
      ),
      h(
        "div",
        {
          style: {
            display: "flex",
            alignItems: "center",
            padding: "8px 16px",
            borderRadius: 999,
            backgroundColor: "#1c4e80",
            color: "#ffffff",
            fontSize: 18,
            fontWeight: 600,
          },
        },
        sectionLabel
      )
    ),
    h(
      "div",
      {
        style: {
          display: "flex",
          flexDirection: "column",
          gap: 18,
          maxWidth: 960,
        },
      },
      h(
        "div",
        {
          style: {
            fontSize: titleSize,
            fontWeight: 700,
            lineHeight: 1.12,
            letterSpacing: "-0.03em",
            color: "#181816",
          },
        },
        title
      ),
      shownDescription
        ? h(
            "div",
            {
              style: {
                fontSize: 28,
                fontWeight: 400,
                lineHeight: 1.38,
                color: "#63625c",
              },
            },
            shownDescription
          )
        : null
    ),
    h(
      "div",
      {
        style: {
          display: "flex",
          alignItems: "center",
          justifyContent: "space-between",
          borderTop: "1px solid #e3e1d9",
          paddingTop: 22,
          fontSize: 20,
          fontWeight: 600,
          color: "#63625c",
        },
      },
      h("div", {}, `${siteHost}${routePath === "/" ? "" : routePath}`),
      h("div", { style: { color: "#1c4e80" } }, "Plastic bags on Amsterdam saddles")
    )
  );
}

const ROUTE_CONFIGS = [
  {
    route: "/",
    outName: "index.jpg",
    htmlRel: "index.html",
    sectionLabel: "Archive grid",
  },
  {
    route: "/map",
    outName: "map.jpg",
    htmlRel: "map.html",
    sectionLabel: "Amsterdam map",
  },
  {
    route: "/about",
    outName: "about.jpg",
    htmlRel: "about.html",
    sectionLabel: "On-device Vision",
  },
];

export async function generateShareCards({ webRoot, outDir, siteOrigin }) {
  const ogDir = path.join(outDir, "og");
  fs.mkdirSync(ogDir, { recursive: true });

  const iconPath = path.join(webRoot, "public", "icon.png");
  const iconDataUri = fs.existsSync(iconPath)
    ? `data:image/png;base64,${fs.readFileSync(iconPath).toString("base64")}`
    : null;
  const siteHost = new URL(siteOrigin).host;

  const generated = [];
  for (const config of ROUTE_CONFIGS) {
    const htmlPath = path.join(outDir, config.htmlRel);
    if (!fs.existsSync(htmlPath)) {
      throw new Error(`og-cards: missing exported HTML ${htmlPath}`);
    }
    const meta = readPageMeta(htmlPath);
    const svg = await satori(
      cardElement({
        title: meta.title,
        description: meta.description,
        routePath: config.route,
        sectionLabel: config.sectionLabel,
        iconDataUri,
        siteHost,
      }),
      {
        width: OG_WIDTH,
        height: OG_HEIGHT,
        fonts,
      }
    );

    const rendered = new Resvg(svg, {
      fitTo: { mode: "width", value: OG_WIDTH },
      background: "#f6f5f1",
    }).render();

    const jpegData = jpeg.encode(
      {
        data: rendered.pixels,
        width: rendered.width,
        height: rendered.height,
      },
      JPEG_QUALITY
    ).data;

    if (jpegData.byteLength > MAX_CARD_BYTES) {
      throw new Error(
        `og-cards: ${config.outName} is ${jpegData.byteLength} bytes, above the ${MAX_CARD_BYTES} byte limit`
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
