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

function mattedPlate({ dataUri, width, height, pad = 6 }) {
  return h(
    "div",
    {
      style: {
        display: "flex",
        padding: pad,
        backgroundColor: "#ffffff",
        border: "1px solid #dad7ce",
        borderRadius: 4,
      },
    },
    dataUri
      ? h("img", {
          src: dataUri,
          width,
          height,
          style: {
            objectFit: "cover",
            borderRadius: 2,
          },
        })
      : h("div", {
          style: {
            width,
            height,
            backgroundColor: "#e6e4dc",
          },
        })
  );
}

function cardElement({
  eyebrow,
  headline,
  description,
  routePath,
  sectionLabel,
  footerTagline,
  iconDataUri,
  plates,
  siteHost,
}) {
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
        alignItems: "stretch",
        justifyContent: "space-between",
        gap: 44,
        padding: "48px 56px",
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
          width: 522,
          display: "flex",
          flexDirection: "column",
          justifyContent: "space-between",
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
              gap: 14,
            },
          },
          iconDataUri
            ? h("img", {
                src: iconDataUri,
                width: 44,
                height: 44,
                style: {
                  borderRadius: 10,
                  border: "1px solid #e3e1d9",
                },
              })
            : null,
          h(
            "div",
            {
              style: {
                fontSize: 28,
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
              padding: "6px 14px",
              borderRadius: 999,
              backgroundColor: "#1c4e80",
              color: "#ffffff",
              fontSize: 15,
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
            gap: 14,
          },
        },
        h(
          "div",
          {
            style: {
              fontSize: 13,
              fontWeight: 600,
              letterSpacing: "0.14em",
              color: "#63625c",
            },
          },
          eyebrow
        ),
        h(
          "div",
          {
            style: {
              fontSize: headlineSize,
              fontWeight: 700,
              lineHeight: 1.08,
              letterSpacing: "-0.03em",
              color: "#181816",
            },
          },
          headline
        ),
        shownDescription
          ? h(
              "div",
              {
                style: {
                  fontSize: 20,
                  fontWeight: 400,
                  lineHeight: 1.42,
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
            paddingTop: 18,
            fontSize: 16,
            fontWeight: 600,
            color: "#63625c",
          },
        },
        h("div", {}, `${siteHost}${routePath === "/" ? "" : routePath}`),
        h("div", { style: { color: "#1c4e80" } }, footerTagline)
      )
    ),
    h(
      "div",
      {
        style: {
          width: 522,
          display: "flex",
          flexDirection: "row",
          alignItems: "center",
          justifyContent: "space-between",
          gap: 14,
        },
      },
      h(
        "div",
        {
          style: {
            display: "flex",
            flexDirection: "column",
            alignItems: "flex-start",
            gap: 10,
          },
        },
        mattedPlate({ dataUri: plates[0], width: 288, height: 360, pad: 8 }),
        h(
          "div",
          {
            style: {
              fontSize: 12,
              fontWeight: 600,
              letterSpacing: "0.1em",
              color: "#63625c",
            },
          },
          "CANAL SIGHTINGS · AMSTERDAM"
        )
      ),
      h(
        "div",
        {
          style: {
            display: "flex",
            flexDirection: "column",
            justifyContent: "center",
            gap: 14,
          },
        },
        mattedPlate({ dataUri: plates[1], width: 192, height: 240, pad: 6 }),
        mattedPlate({ dataUri: plates[2], width: 192, height: 240, pad: 6 })
      )
    )
  );
}

export async function generateShareCards({ webRoot, outDir, siteOrigin, siteCopy }) {
  const ogDir = path.join(outDir, "og");
  fs.mkdirSync(ogDir, { recursive: true });

  const iconDataUri = loadDataUri(path.join(webRoot, "public", "icon.png"), "image/png");
  const plates = [
    loadDataUri(path.join(webRoot, "public", "og-plates", "plate-1.jpg"), "image/jpeg"),
    loadDataUri(path.join(webRoot, "public", "og-plates", "plate-2.jpg"), "image/jpeg"),
    loadDataUri(path.join(webRoot, "public", "og-plates", "plate-3.jpg"), "image/jpeg"),
  ];
  const siteHost = new URL(siteOrigin).host;

  const routeConfigs = [
    {
      route: "/",
      outName: "index.jpg",
      htmlRel: "index.html",
      eyebrow: siteCopy.home.eyebrow,
      headline: siteCopy.home.ogHeadline,
      description: siteCopy.home.description,
      sectionLabel: siteCopy.home.ogSectionLabel,
      footerTagline: siteCopy.home.ogFooterTagline,
    },
    {
      route: "/map",
      outName: "map.jpg",
      htmlRel: "map.html",
      eyebrow: siteCopy.home.eyebrow,
      headline: siteCopy.map.ogHeadline,
      description: siteCopy.map.description,
      sectionLabel: siteCopy.map.ogSectionLabel,
      footerTagline: siteCopy.map.ogFooterTagline,
    },
    {
      route: "/about",
      outName: "about.jpg",
      htmlRel: "about.html",
      eyebrow: siteCopy.home.eyebrow,
      headline: siteCopy.about.ogHeadline,
      description: siteCopy.about.description,
      sectionLabel: siteCopy.about.ogSectionLabel,
      footerTagline: siteCopy.about.ogFooterTagline,
    },
  ];

  const generated = [];
  for (const config of routeConfigs) {
    const htmlPath = path.join(outDir, config.htmlRel);
    if (!fs.existsSync(htmlPath)) {
      throw new Error(`og-cards: missing exported HTML ${htmlPath}`);
    }

    const svg = await satori(
      cardElement({
        eyebrow: config.eyebrow,
        headline: config.headline,
        description: config.description,
        routePath: config.route,
        sectionLabel: config.sectionLabel,
        footerTagline: config.footerTagline,
        iconDataUri,
        plates,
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
