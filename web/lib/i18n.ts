import siteCopyEn from "./site-copy.json";
import siteCopyNl from "./site-copy.nl.json";

export type Locale = "en" | "nl";

export type SiteCopy = typeof siteCopyEn;

const SITE_COPY: Record<Locale, SiteCopy> = {
  en: siteCopyEn,
  nl: siteCopyNl,
};

export function getSiteCopy(locale: Locale = "en"): SiteCopy {
  return SITE_COPY[locale] ?? siteCopyEn;
}

export function localeFromPathname(pathname: string | null | undefined): Locale {
  if (!pathname) return "en";
  return pathname === "/nl" || pathname.startsWith("/nl/") ? "nl" : "en";
}

export function stripLocalePrefix(pathname: string): {
  locale: Locale;
  path: string;
} {
  if (pathname === "/nl") {
    return { locale: "nl", path: "/" };
  }
  if (pathname.startsWith("/nl/")) {
    return { locale: "nl", path: pathname.slice(3) || "/" };
  }
  return { locale: "en", path: pathname || "/" };
}

export function localizePath(path: string, locale: Locale): string {
  const { path: bare } = stripLocalePrefix(path || "/");
  const normalized = bare.startsWith("/") ? bare : `/${bare}`;
  if (locale === "en") return normalized;
  return normalized === "/" ? "/nl" : `/nl${normalized}`;
}

export function alternateLanguagesFor(barePath: string): Record<string, string> {
  const normalized = barePath.startsWith("/") ? barePath : `/${barePath}`;
  const nlPath = normalized === "/" ? "/nl" : `/nl${normalized}`;
  return {
    en: normalized,
    nl: nlPath,
    "x-default": normalized,
  };
}

/**
 * Dutch label overrides keyed by canonical taxonomy ID.
 * Proper nouns (Albert Heijn, VanMoof, HEMA, Omafiets, etc.) stay untranslated.
 */
export const TAXONOMY_NL_LABELS: Record<string, string> = {
  // bagOrigin generic entries
  mailer: "Verzendzak",
  produce: "Groentezakje",
  unbranded: "Merkloos",
  tote: "Stoffen tas",
  other: "Overig",
  // bagType
  grocery: "Supermarkttas",
  garbage: "Vuilniszak",
  "saddle-cover": "Zadelhoes",
  // bagColor
  blue: "Blauw",
  yellow: "Geel",
  white: "Wit",
  black: "Zwart",
  clear: "Doorzichtig",
  red: "Rood",
  green: "Groen",
  orange: "Oranje",
  grey: "Grijs",
  multicolor: "Meerkleurig",
  // bikeBrand generic
  unknown: "Onbekend",
  // integrity
  intact: "Heel",
  torn: "Gescheurd",
  waterlogged: "Doorweekt",
  textile: "Textiel",
  // bikeState
  parked: "Geparkeerd",
  mounted: "In gebruik",
  // saddleFacing
  left: "Links",
  right: "Rechts",
  // timeOfDay
  morning: "Ochtend",
  afternoon: "Middag",
  evening: "Avond",
  night: "Nacht",
};

export function translateTaxonomyLabel(
  id: string | null | undefined,
  englishLabel: string,
  locale: Locale = "en"
): string {
  if (locale !== "nl" || !id) return englishLabel;
  return TAXONOMY_NL_LABELS[id.toLowerCase()] ?? englishLabel;
}

export interface UiCopy {
  nav: {
    primaryAria: string;
    prints: string;
    archive: string;
    map: string;
    about: string;
    platesCount: (n: number) => string;
    languageSwitcherAria: string;
  };
  prints: {
    description: string;
    heading: string;
    intro: string;
    edition: (two: number, three: number, four: number) => string;
    total: (prints: number) => string;
    grows: string;
    empty: string;
    canChange: string;
    notReleased: string;
    available: string;
    sold: string;
    emailLabel: string;
    notifyButton: string;
    askButton: string;
    asked: string;
    askError: string;
    usedUp: (photos: number, size: string) => string;
    mapCaption: (photos: number) => string;
    allPrints: string;
    partOf: string;
  };
  footer: {
    updated: (day: string) => string;
    about: string;
  };
  archive: {
    catalogAria: string;
    emptyPublished: string;
    emptyFiltered: string;
    all: string;
    clearFilters: string;
    platesOf: (shown: number, total: number) => string;
    showingOf: (shown: number, total: number) => string;
    loadMore: (next: number) => string;
    showAll: string;
    sortLabel: string;
    sortOptions: {
      newest: string;
      oldest: string;
      neighborhood: string;
    };
    filters: {
      neighborhood: string;
      bagOrigin: string;
      bagType: string;
      color: string;
      brand: string;
      condition: string;
      time: string;
      bikeState: string;
      saddleFacing: string;
    };
  };
  map: {
    all: string;
    fitSightings: string;
    cityView: string;
    bagColors: string;
    neighborhoods: string;
    darkMap: string;
    mapRegionAria: string;
    loadingMap: string;
    loadingOutlines: string;
    outlinesError: string;
    hint: string;
    clearSelection: string;
    recentSightings: string;
    districtSightings: (district: string) => string;
    noSightings: string;
    showFewer: string;
    showAllCount: (n: number) => string;
    tooltipSightings: (count: number, place: string) => string;
    tooltipLatest: (date: string) => string;
  };
  about: {
    sourceOnGitHub: string;
    geographicReach: string;
    plates: string;
    neighborhoods: string;
    districts: string;
    noEntries: string;
    breakdowns: {
      bagOrigins: string;
      bikeBrands: string;
      bagColors: string;
      districts: string;
      cameras: string;
    };
    ml: {
      scorecardTitle: string;
      electricBikes: string;
      scannedByVision: (n: number) => string;
      trainedByHand: string;
      acrossStoreBrands: (n: number) => string;
      autoClassified: string;
      colorsInferred: (n: number) => string;
      measuredAccuracy: string;
      growingSet: string;
      leaveOneOut: (correct: number, total: number) => string;
      needsTwoPerStore: string;
      howMeasuredTitle: string;
      steps: Array<{
        step: string;
        name: string;
        signal: string;
        detail: string;
      }>;
      howModelReadsTitle: string;
      liveTracePrefix: string;
      defaultModelName: string;
      step1: string;
      step2: string;
      dominantBagColor: string;
      printedTextOcr: string;
      noOcrSpotted: string;
      visionExtractNote: string;
      step3: string;
      tagMoreExamples: string;
      knnNote: string;
      step4: string;
      bagOrigin: string;
      bagColor: string;
      bikeBrand: string;
      openPlate: string;
      collectionTitle: string;
      collectionSubtitle: string;
      visualClusters: string;
      colorSpectrum: string;
      clusterMapAria: string;
      runScanAllNote: string;
      bagPrefix: string;
      bikePrefix: string;
    };
  };
  print: {
    pageTitle: (siteName: string) => string;
    volumeHeading: (siteName: string) => string;
    intro: string;
    browseArchive: string;
    aboutProject: string;
    hide: string;
    viewer: {
      sectionAria: string;
      spreadView: string;
      overviewView: string;
      jumpLabel: string;
      previous: string;
      next: string;
      cover: string;
      pagesCount: (n: number) => string;
      spreadOf: (current: number, total: number) => string;
      pageRange: (left: number | null, right: number | null) => string;
      preparing: string;
      joinWaitlist: string;
      keyboardHint: string;
      blankPage: string;
      coverLabel: string;
    };
  };
  grid: {
    title: (n: number) => string;
    plateCount: (n: number) => string;
    span: (from: string, to: string) => string;
    facingLeft: string;
    facingRight: string;
    rows: {
      size: string;
      rule: string;
      issued: string;
      captured: string;
      neighborhoods: string;
    };
  };
  specimen: {
    breadcrumbAria: string;
    fullPlateJpeg: string;
    notes: string;
    previous: string;
    next: string;
    mapLink: string;
    unknown: string;
    outsideAmsterdam: string;
    belowPrintFloor: string;
    modelWord: string;
    onConnector: string;
    rows: {
      captured: string;
      timeOfDay: string;
      neighborhood: string;
      bikeBrand: string;
      bagOrigin: string;
      bagType: string;
      bagColor: string;
      integrity: string;
      bikeState: string;
      facing: string;
      detectedText: string;
      cameraProfile: string;
      camera: string;
      lens: string;
      focalLength: string;
      aspectRatio: string;
      opticalLongEdge: string;
      sourceCaptures: string;
    };
  };
}

const UI_COPY: Record<Locale, UiCopy> = {
  en: {
    nav: {
      primaryAria: "Primary",
      prints: "Prints",
      archive: "Archive",
      map: "Map",
      about: "About",
      platesCount: (n) => `${n} plates`,
      languageSwitcherAria: "Language",
    },
    prints: {
      description: "One-of-one prints of bagged saddles in Amsterdam. No two prints of one size share a photo.",
      heading: "Every print exists once.",
      intro: "Each print is a set of bikes that match on a few things: the type of bag, the make of bike where I can tell it, and which way the saddle points. The type of bag is the shop it came from, or its colour when there's no shop to name. No two prints of one size share a photo, so a print can't be made twice.",
      edition: (two, three, four) => `${two} at 2×2 · ${three} at 3×3 · ${four} at 4×4`,
      total: (prints) => `${prints} prints`,
      grows: "The edition grows as I photograph more.",
      empty: "The first prints aren't released yet.",
      canChange: "Until then, these sets can still change.",
      notReleased: "Not released",
      available: "Available",
      sold: "Sold",
      emailLabel: "Email",
      notifyButton: "Tell me when they open",
      askButton: "Ask about this print",
      asked: "Got it. I'll email you.",
      askError: "Couldn't send. Try again.",
      usedUp: (photos, size) => `These ${photos} photos won't be in any other ${size} print.`,
      mapCaption: (photos) => `All ${photos} photos, oldest first`,
      allPrints: "All prints",
      partOf: "Part of",
    },
    footer: {
      updated: (day) => `Updated ${day}`,
      about: "About",
    },
    archive: {
      catalogAria: "Specimen catalog",
      emptyPublished: "No plates published yet.",
      emptyFiltered: "No specimens match the selected filters.",
      all: "All",
      clearFilters: "Clear filters",
      platesOf: (shown, total) =>
        shown === total ? `${total} plates` : `${shown} of ${total} plates`,
      showingOf: (shown, total) => `Showing ${shown} of ${total}`,
      loadMore: (next) => `Load more (+${next})`,
      showAll: "Show all",
      sortLabel: "Sort",
      sortOptions: {
        newest: "Newest",
        oldest: "Oldest",
        neighborhood: "Neighborhood",
      },
      filters: {
        neighborhood: "Neighborhood",
        bagOrigin: "Bag origin",
        bagType: "Bag type",
        color: "Color",
        brand: "Brand",
        condition: "Condition",
        time: "Time",
        bikeState: "Bike state",
        saddleFacing: "Saddle facing",
      },
    },
    map: {
      all: "All",
      fitSightings: "Fit sightings",
      cityView: "City view",
      bagColors: "Bag colors",
      neighborhoods: "Neighborhoods",
      darkMap: "Dark map",
      mapRegionAria: "Central Amsterdam street map of electric bike sightings",
      loadingMap: "Loading Amsterdam street map...",
      loadingOutlines: "Loading neighborhood outlines...",
      outlinesError: "Could not load neighborhood outlines.",
      hint: "Click a marker to inspect a bike. Larger bubbles hold multiple sightings at the same spot.",
      clearSelection: "Clear selection",
      recentSightings: "Recent sightings",
      districtSightings: (district) => `${district} sightings`,
      noSightings: "No published sightings in this selection.",
      showFewer: "Show fewer",
      showAllCount: (n) => `Show all (${n})`,
      tooltipSightings: (count, place) => `${count} sightings · ${place}`,
      tooltipLatest: (date) => `Latest ${date}`,
    },
    about: {
      sourceOnGitHub: "Source on GitHub",
      geographicReach: "Geographic reach",
      plates: "Plates",
      neighborhoods: "Neighborhoods",
      districts: "Districts",
      noEntries: "No entries yet.",
      breakdowns: {
        bagOrigins: "Bag origins",
        bikeBrands: "Bike brands",
        bagColors: "Bag colors",
        districts: "Districts",
        cameras: "Cameras",
      },
      ml: {
        scorecardTitle: "Model scorecard",
        electricBikes: "Electric bikes",
        scannedByVision: (n) => `${n} scanned by Vision`,
        trainedByHand: "Trained by hand",
        acrossStoreBrands: (n) => `Across ${n} store brands`,
        autoClassified: "Auto-classified",
        colorsInferred: (n) => `${n} colors inferred`,
        measuredAccuracy: "Measured accuracy",
        growingSet: "Growing set",
        leaveOneOut: (correct, total) => `${correct}/${total} leave-one-out`,
        needsTwoPerStore: "Needs 2+ per store",
        howMeasuredTitle: "How each plate is measured",
        steps: [
          {
            step: "01",
            name: "Shape",
            signal: "Apple Vision FeaturePrint",
            detail:
              "Turns each 4:5 crop into a visual vector and votes across the nearest hand-labeled bags by cosine similarity.",
          },
          {
            step: "02",
            name: "Colour",
            signal: "24-bin HSV histogram",
            detail:
              "Samples the centre of the saddle separately from brand so inside-out or plain blue plastic stays Blue.",
          },
          {
            step: "03",
            name: "Text",
            signal: "Dutch & English OCR",
            detail:
              "Reads printed shop logos and stray text near the seat, boosting matching store candidates.",
          },
          {
            step: "04",
            name: "Scale & facing",
            signal: "Saliency + direction",
            detail:
              "Attention saliency measures how much of the frame the bag fills; full-frame prints classify left vs. right facing.",
          },
          {
            step: "05",
            name: "Place & time",
            signal: "10 m grid, zero EXIF",
            detail:
              "Resolves Amsterdam neighbourhoods offline, strips all camera EXIF, and snaps public map pins to 10 m.",
          },
        ],
        howModelReadsTitle: "How the model reads one saddle",
        liveTracePrefix: "Live trace from the archive using ",
        defaultModelName: "on-device Apple Vision",
        step1: "1. Auto-framed plate",
        step2: "2. Extracted signals",
        dominantBagColor: "Dominant bag color",
        printedTextOcr: "Printed text (OCR)",
        noOcrSpotted:
          "No printed text spotted; matched by shape and color histogram.",
        visionExtractNote:
          "Apple Vision extracts a saddle embedding plus a 24-bin color histogram locally on macOS.",
        step3: "3. Nearest hand-labeled bikes",
        tagMoreExamples:
          "Tag more training examples across brands to compare nearest neighbors here.",
        knnNote: "k-NN similarity fused with per-brand prototypes.",
        step4: "4. Published result",
        bagOrigin: "Bag origin",
        bagColor: "Bag color",
        bikeBrand: "Bike brand",
        openPlate: "Open plate",
        collectionTitle: "How the model sees the collection",
        collectionSubtitle:
          "Similar bags land near each other in two dimensions. Ringed dots are hand-labeled training bikes.",
        visualClusters: "Visual clusters",
        colorSpectrum: "Color spectrum",
        clusterMapAria: "2D visual cluster map of bicycle saddle bags",
        runScanAllNote:
          "Run Scan All in Dry on macOS to generate 2D cluster coordinates.",
        bagPrefix: "Bag:",
        bikePrefix: "Bike:",
      },
    },
    print: {
      pageTitle: (siteName) => `Print edition | ${siteName}`,
      volumeHeading: (siteName) => `${siteName}, Volume I`,
      intro:
        "A numbered first print run of around 100 pages, sequenced from the live street archive with Amsterdam map, field index, and plates grouped by bag origin, direction, and frame scale.",
      browseArchive: "Browse archive",
      aboutProject: "About the project",
      hide: "Hide",
      viewer: {
        sectionAria: "Live book dummy preview",
        spreadView: "Spreads",
        overviewView: "Overview",
        jumpLabel: "Section",
        previous: "Previous",
        next: "Next",
        cover: "Cover",
        pagesCount: (n) => `${n} pages`,
        spreadOf: (current, total) => `Spread ${current} / ${total}`,
        pageRange: (left, right) =>
          left != null && right != null
            ? `pp. ${left}-${right}`
            : `p. ${left ?? right ?? 1}`,
        preparing: "Preparing live book dummy...",
        joinWaitlist: "Join waitlist",
        keyboardHint: "Use arrow keys or click a page to turn spreads.",
        blankPage: "Blank page",
        coverLabel: "Cover",
      },
    },
    grid: {
      title: (n) => `Grid No. ${String(n).padStart(3, "0")}`,
      plateCount: (n) => `${n} plates`,
      span: (from, to) => `${from} to ${to}`,
      facingLeft: "facing left",
      facingRight: "facing right",
      rows: {
        size: "Size",
        rule: "Rule",
        issued: "Issued",
        captured: "Captured",
        neighborhoods: "Neighborhoods",
      },
    },
    specimen: {
      breadcrumbAria: "Breadcrumb",
      fullPlateJpeg: "Full plate JPEG",
      notes: "Notes",
      previous: "Previous",
      next: "Next",
      mapLink: "Map",
      unknown: "Unknown",
      outsideAmsterdam: "Outside Amsterdam",
      belowPrintFloor: " (below print floor)",
      modelWord: "model",
      onConnector: " on ",
      rows: {
        captured: "Captured",
        timeOfDay: "Time of day",
        neighborhood: "Neighborhood",
        bikeBrand: "Bike brand",
        bagOrigin: "Bag origin",
        bagType: "Bag type",
        bagColor: "Bag color",
        integrity: "Integrity",
        bikeState: "Bike state",
        facing: "Facing",
        detectedText: "Detected text",
        cameraProfile: "Camera profile",
        camera: "Camera",
        lens: "Lens",
        focalLength: "Focal length",
        aspectRatio: "Aspect ratio",
        opticalLongEdge: "Optical long edge",
        sourceCaptures: "Source captures",
      },
    },
  },
  nl: {
    nav: {
      primaryAria: "Hoofdnavigatie",
      prints: "Prints",
      archive: "Archief",
      map: "Kaart",
      about: "Over",
      platesCount: (n) => `${n} platen`,
      languageSwitcherAria: "Taal",
    },
    prints: {
      description: "Unieke prints van ingepakte zadels in Amsterdam. Twee prints van hetzelfde formaat delen nooit een foto.",
      heading: "Elke print bestaat maar een keer.",
      intro: "Elke print is een reeks fietsen die op een paar punten overeenkomen: het type tas, het fietsmerk als ik dat kan zien, en de kant die het zadel op wijst. Het type tas is de winkel waar hij vandaan komt, of de kleur als er geen winkel op staat. Twee prints van hetzelfde formaat delen nooit een foto, dus een print kan niet twee keer gemaakt worden.",
      edition: (two, three, four) => `${two} in 2×2 · ${three} in 3×3 · ${four} in 4×4`,
      total: (prints) => `${prints} prints`,
      grows: "De oplage groeit als ik meer fotografeer.",
      empty: "De eerste prints zijn nog niet uitgebracht.",
      canChange: "Tot die tijd kunnen deze reeksen nog veranderen.",
      notReleased: "Niet uitgebracht",
      available: "Beschikbaar",
      sold: "Verkocht",
      emailLabel: "E-mail",
      notifyButton: "Laat het me weten",
      askButton: "Vraag naar deze print",
      asked: "Ontvangen. Ik mail je.",
      askError: "Versturen lukte niet. Probeer opnieuw.",
      usedUp: (photos, size) => `Deze ${photos} foto's komen in geen andere ${size}-print.`,
      mapCaption: (photos) => `Alle ${photos} foto's, oudste eerst`,
      allPrints: "Alle prints",
      partOf: "Onderdeel van",
    },
    footer: {
      updated: (day) => `Bijgewerkt ${day}`,
      about: "Over",
    },
    archive: {
      catalogAria: "Catalogus",
      emptyPublished: "Nog geen platen gepubliceerd.",
      emptyFiltered: "Geen waarnemingen voor deze filters.",
      all: "Alle",
      clearFilters: "Wis filters",
      platesOf: (shown, total) =>
        shown === total ? `${total} platen` : `${shown} van ${total} platen`,
      showingOf: (shown, total) => `${shown} van ${total} getoond`,
      loadMore: (next) => `Laad meer (+${next})`,
      showAll: "Toon alles",
      sortLabel: "Sorteer",
      sortOptions: {
        newest: "Nieuwste",
        oldest: "Oudste",
        neighborhood: "Buurt",
      },
      filters: {
        neighborhood: "Buurt",
        bagOrigin: "Herkomst tas",
        bagType: "Type tas",
        color: "Kleur",
        brand: "Fietsmerk",
        condition: "Staat",
        time: "Dagdeel",
        bikeState: "Fietsstatus",
        saddleFacing: "Richting zadel",
      },
    },
    map: {
      all: "Alle",
      fitSightings: "Passend tonen",
      cityView: "Stadsbeeld",
      bagColors: "Taskleuren",
      neighborhoods: "Buurten",
      darkMap: "Donkere kaart",
      mapRegionAria:
        "Stratenkaart van Amsterdam met waarnemingen van elektrische fietsen",
      loadingMap: "Stratenkaart van Amsterdam laden...",
      loadingOutlines: "Buurtgrenzen laden...",
      outlinesError: "Kon buurtgrenzen niet laden.",
      hint: "Klik op een punt om een fiets te bekijken. Grotere stippen bevatten meerdere waarnemingen op dezelfde plek.",
      clearSelection: "Wis selectie",
      recentSightings: "Recente waarnemingen",
      districtSightings: (district) => `Waarnemingen in ${district}`,
      noSightings: "Geen gepubliceerde waarnemingen in deze selectie.",
      showFewer: "Toon minder",
      showAllCount: (n) => `Toon alles (${n})`,
      tooltipSightings: (count, place) => `${count} waarnemingen · ${place}`,
      tooltipLatest: (date) => `Laatste ${date}`,
    },
    about: {
      sourceOnGitHub: "Broncode op GitHub",
      geographicReach: "Geografisch bereik",
      plates: "Platen",
      neighborhoods: "Buurten",
      districts: "Wijken",
      noEntries: "Nog geen gegevens.",
      breakdowns: {
        bagOrigins: "Herkomst tas",
        bikeBrands: "Fietsmerken",
        bagColors: "Taskleuren",
        districts: "Wijken",
        cameras: "Camera's",
      },
      ml: {
        scorecardTitle: "Modeloverzicht",
        electricBikes: "Elektrische fietsen",
        scannedByVision: (n) => `${n} gescand met Vision`,
        trainedByHand: "Handmatig gelabeld",
        acrossStoreBrands: (n) => `Over ${n} winkelmerken`,
        autoClassified: "Automatisch ingedeeld",
        colorsInferred: (n) => `${n} kleuren bepaald`,
        measuredAccuracy: "Gemeten nauwkeurigheid",
        growingSet: "Groeiende set",
        leaveOneOut: (correct, total) => `${correct}/${total} leave-one-out`,
        needsTwoPerStore: "Minstens 2 per winkel nodig",
        howMeasuredTitle: "Hoe elke plaat wordt gemeten",
        steps: [
          {
            step: "01",
            name: "Vorm",
            signal: "Apple Vision FeaturePrint",
            detail:
              "Zet elke 4:5-uitsnede om in een beeldvector en vergelijkt die op cosinusgelijkenis met de dichtstbijzijnde handmatig gelabelde tasjes.",
          },
          {
            step: "02",
            name: "Kleur",
            signal: "24-bins HSV-histogram",
            detail:
              "Meet het midden van het zadel los van het merk, zodat binnenstebuiten of merkloos blauw plastic gewoon Blauw blijft.",
          },
          {
            step: "03",
            name: "Tekst",
            signal: "Nederlandse & Engelse OCR",
            detail:
              "Leest gedrukte winkellogo's en losse tekst rond het zadel en geeft passende winkels extra gewicht.",
          },
          {
            step: "04",
            name: "Schaal & richting",
            signal: "Opvallendheid + richting",
            detail:
              "Meet hoeveel van het kader het tasje vult en bepaalt op basis van het volledige beeld of het zadel naar links of rechts wijst.",
          },
          {
            step: "05",
            name: "Plek & tijd",
            signal: "10 m raster, geen EXIF",
            detail:
              "Bepaalt Amsterdamse buurten offline, verwijdert alle camera-EXIF en rondt publieke kaartpunten af op 10 m.",
          },
        ],
        howModelReadsTitle: "Hoe het model een zadel leest",
        liveTracePrefix: "Live voorbeeld uit het archief met ",
        defaultModelName: "lokaal Apple Vision-model",
        step1: "1. Automatisch gekaderde plaat",
        step2: "2. Gemeten signalen",
        dominantBagColor: "Dominante taskleur",
        printedTextOcr: "Gedrukte tekst (OCR)",
        noOcrSpotted:
          "Geen gedrukte tekst herkend; gematcht op vorm en kleurhistogram.",
        visionExtractNote:
          "Apple Vision berekent lokaal op macOS een beeldvector en een 24-bins kleurhistogram van het zadel.",
        step3: "3. Dichtstbijzijnde handmatige voorbeelden",
        tagMoreExamples:
          "Label meer voorbeelden over verschillende merken om hier de dichtstbijzijnde buren te zien.",
        knnNote: "k-NN-gelijkenis gecombineerd met merkprototypen.",
        step4: "4. Gepubliceerd resultaat",
        bagOrigin: "Herkomst tas",
        bagColor: "Taskleur",
        bikeBrand: "Fietsmerk",
        openPlate: "Open plaat",
        collectionTitle: "Hoe het model de verzameling ziet",
        collectionSubtitle:
          "Vergelijkbare tasjes liggen in twee dimensies dicht bij elkaar. Stippen met een rand zijn handmatig gelabelde voorbeelden.",
        visualClusters: "Beeldclusters",
        colorSpectrum: "Kleurspectrum",
        clusterMapAria: "2D-clusterkaart van fietszadeltasjes",
        runScanAllNote:
          "Draai Scan All in Dry op macOS om 2D-clustercoordinaten te berekenen.",
        bagPrefix: "Tas:",
        bikePrefix: "Fiets:",
      },
    },
    print: {
      pageTitle: (siteName) => `Boekuitgave | ${siteName}`,
      volumeHeading: (siteName) => `${siteName}, Deel I`,
      intro:
        "Een genummerde eerste druk van rond de 100 pagina's, samengesteld uit het live straatarchief met Amsterdamse kaart, veldindex en platen geordend op herkomst, richting en beeldschaal.",
      browseArchive: "Bekijk het archief",
      aboutProject: "Over het project",
      hide: "Verberg",
      viewer: {
        sectionAria: "Live voorvertoning van het boek",
        spreadView: "Spreads",
        overviewView: "Overzicht",
        jumpLabel: "Hoofdstuk",
        previous: "Vorige",
        next: "Volgende",
        cover: "Omslag",
        pagesCount: (n) => `${n} pagina's`,
        spreadOf: (current, total) => `Spread ${current} / ${total}`,
        pageRange: (left, right) =>
          left != null && right != null
            ? `p. ${left}-${right}`
            : `p. ${left ?? right ?? 1}`,
        preparing: "Live boekdummy voorbereiden...",
        joinWaitlist: "Op de wachtlijst",
        keyboardHint: "Gebruik pijltjestoetsen of klik op een pagina om te bladeren.",
        blankPage: "Blanco pagina",
        coverLabel: "Omslag",
      },
    },
    grid: {
      title: (n) => `Grid nr. ${String(n).padStart(3, "0")}`,
      plateCount: (n) => `${n} platen`,
      span: (from, to) => `${from} tot ${to}`,
      facingLeft: "naar links",
      facingRight: "naar rechts",
      rows: {
        size: "Formaat",
        rule: "Regel",
        issued: "Uitgegeven",
        captured: "Gefotografeerd",
        neighborhoods: "Buurten",
      },
    },
    specimen: {
      breadcrumbAria: "Kruimelpad",
      fullPlateJpeg: "Volledige plaat JPEG",
      notes: "Notities",
      previous: "Vorige",
      next: "Volgende",
      mapLink: "Kaart",
      unknown: "Onbekend",
      outsideAmsterdam: "Buiten Amsterdam",
      belowPrintFloor: " (onder drukwerkdrempel)",
      modelWord: "model",
      onConnector: " op ",
      rows: {
        captured: "Gefotografeerd",
        timeOfDay: "Dagdeel",
        neighborhood: "Buurt",
        bikeBrand: "Fietsmerk",
        bagOrigin: "Herkomst tas",
        bagType: "Type tas",
        bagColor: "Taskleur",
        integrity: "Staat",
        bikeState: "Fietsstatus",
        facing: "Richting",
        detectedText: "Herkende tekst",
        cameraProfile: "Cameraprofiel",
        camera: "Camera",
        lens: "Lens",
        focalLength: "Brandpuntsafstand",
        aspectRatio: "Beeldverhouding",
        opticalLongEdge: "Optische lange zijde",
        sourceCaptures: "Bronopnamen",
      },
    },
  },
};

export function getUiCopy(locale: Locale = "en"): UiCopy {
  return UI_COPY[locale] ?? UI_COPY.en;
}
