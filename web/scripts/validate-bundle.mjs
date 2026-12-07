import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const webRoot = path.resolve(__dirname, "..");
const repoRoot = path.resolve(webRoot, "..");

const schemaPath = path.join(repoRoot, "spec/bundle.schema.json");
const defaultSpecimensPath = path.join(webRoot, "data/specimens.json");

function isNullableString(val) {
  return val === null || typeof val === "string";
}

function isNullableNumber(val) {
  return val === null || (typeof val === "number" && Number.isFinite(val));
}

function assert(cond, msg) {
  if (!cond) {
    throw new Error(msg);
  }
}

function isUnitNumber(val) {
  return typeof val === "number" && Number.isFinite(val) && val >= 0 && val <= 1;
}

function isNullableUnitNumber(val) {
  return val === null || isUnitNumber(val);
}

const UUID_REGEX = /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/;
const LABEL_SOURCES = new Set(["human", "model"]);

function validateMlSummary(summary, schema) {
  if (summary === null || summary === undefined) return;
  assert(summary && typeof summary === "object" && !Array.isArray(summary), "mlSummary must be an object or null");
  const def = schema.properties.mlSummary;
  const required = def.required;
  const allowed = new Set(Object.keys(def.properties));
  for (const key of required) {
    assert(Object.prototype.hasOwnProperty.call(summary, key), `mlSummary missing ${key}`);
  }
  for (const key of Object.keys(summary)) {
    assert(allowed.has(key), `mlSummary unexpected key: ${key}`);
  }
  assert(typeof summary.modelName === "string" && summary.modelName.length > 0, "mlSummary.modelName invalid");
  for (const intKey of [
    "scannedCount",
    "handLabeledBagOriginCount",
    "modelClassifiedBagOriginCount",
    "modelClassifiedBagColorCount",
    "modelClassifiedBikeBrandCount",
    "distinctBagBrandsTrained",
    "leaveOneOutEvaluatedCount",
    "leaveOneOutCorrectCount",
  ]) {
    assert(Number.isInteger(summary[intKey]) && summary[intKey] >= 0, `mlSummary.${intKey} invalid`);
  }
  assert(isNullableUnitNumber(summary.leaveOneOutAccuracy), "mlSummary.leaveOneOutAccuracy invalid");
  assert(
    summary.exemplarSpecimenId === null || (typeof summary.exemplarSpecimenId === "string" && UUID_REGEX.test(summary.exemplarSpecimenId)),
    "mlSummary.exemplarSpecimenId invalid"
  );
  assert(Array.isArray(summary.exemplarNeighbors), "mlSummary.exemplarNeighbors must be an array");
  for (let i = 0; i < summary.exemplarNeighbors.length; i += 1) {
    const n = summary.exemplarNeighbors[i];
    assert(n && typeof n === "object" && !Array.isArray(n), `mlSummary.exemplarNeighbors[${i}] invalid`);
    assert(Object.keys(n).length === 3, `mlSummary.exemplarNeighbors[${i}] unexpected keys`);
    assert(typeof n.specimenId === "string" && UUID_REGEX.test(n.specimenId), `mlSummary.exemplarNeighbors[${i}].specimenId invalid`);
    assert(isUnitNumber(n.similarity), `mlSummary.exemplarNeighbors[${i}].similarity invalid`);
    assert(typeof n.bagOrigin === "string" && n.bagOrigin.length > 0, `mlSummary.exemplarNeighbors[${i}].bagOrigin invalid`);
  }
}

export function validateBundleObject(data, schema) {
  assert(data && typeof data === "object" && !Array.isArray(data), "Bundle root must be an object");

  for (const key of schema.required) {
    assert(Object.prototype.hasOwnProperty.call(data, key), `Missing required root key: ${key}`);
  }
  const rootAllowed = new Set(Object.keys(schema.properties));
  for (const key of Object.keys(data)) {
    assert(rootAllowed.has(key), `Unexpected root key: ${key}`);
  }

  assert(data.schemaVersion === 1, "schemaVersion must be 1");
  assert(typeof data.exportedAt === "string" && !Number.isNaN(Date.parse(data.exportedAt)), "exportedAt must be ISO date-time");
  assert(Number.isInteger(data.taxonomyVersion) && data.taxonomyVersion >= 1, "taxonomyVersion must be integer >= 1");
  assert(schema.properties.gpsPolicy.enum.includes(data.gpsPolicy), `Invalid gpsPolicy: ${data.gpsPolicy}`);
  if (Object.prototype.hasOwnProperty.call(data, "mlSummary")) {
    validateMlSummary(data.mlSummary, schema);
  }
  assert(Array.isArray(data.specimens), "specimens must be an array");

  const specDef = schema.$defs.specimen;
  const specAllowed = new Set(Object.keys(specDef.properties));
  const locDef = specDef.properties.location;
  const taxDef = specDef.properties.taxonomy;
  const camDef = specDef.properties.camera;
  const frameDef = specDef.properties.framing;
  const imgDef = specDef.properties.images;

  const seenSlugs = new Set();

  for (let i = 0; i < data.specimens.length; i++) {
    const s = data.specimens[i];
    const prefix = `specimens[${i}]`;
    assert(s && typeof s === "object" && !Array.isArray(s), `${prefix} must be an object`);
    for (const key of specDef.required) {
      assert(Object.prototype.hasOwnProperty.call(s, key), `${prefix} missing required key: ${key}`);
    }
    for (const key of Object.keys(s)) {
      assert(specAllowed.has(key), `${prefix} has unexpected key: ${key}`);
    }

    assert(typeof s.id === "string" && s.id.length > 0, `${prefix}.id must be UUID string`);
    assert(typeof s.slug === "string" && /^[a-z0-9-]+$/.test(s.slug), `${prefix}.slug invalid: ${s.slug}`);
    assert(!seenSlugs.has(s.slug), `Duplicate slug: ${s.slug}`);
    seenSlugs.add(s.slug);

    assert(typeof s.capturedAt === "string" && !Number.isNaN(Date.parse(s.capturedAt)), `${prefix}.capturedAt invalid`);
    assert(typeof s.curatedAt === "string" && !Number.isNaN(Date.parse(s.curatedAt)), `${prefix}.curatedAt invalid`);
    assert(Number.isInteger(s.captureCount) && s.captureCount >= 1, `${prefix}.captureCount invalid`);
    if (Object.prototype.hasOwnProperty.call(s, "notes")) {
      assert(isNullableString(s.notes), `${prefix}.notes must be string or null`);
    }

    // Location
    for (const k of locDef.required) {
      assert(Object.prototype.hasOwnProperty.call(s.location, k), `${prefix}.location missing ${k}`);
    }
    for (const k of Object.keys(s.location)) {
      assert(Object.prototype.hasOwnProperty.call(locDef.properties, k), `${prefix}.location unexpected ${k}`);
    }
    assert(isNullableString(s.location.buurtCode), `${prefix}.location.buurtCode invalid`);
    assert(isNullableString(s.location.buurtName), `${prefix}.location.buurtName invalid`);
    assert(isNullableString(s.location.wijkName), `${prefix}.location.wijkName invalid`);
    assert(isNullableString(s.location.stadsdeelName), `${prefix}.location.stadsdeelName invalid`);
    assert(typeof s.location.outsideAmsterdam === "boolean", `${prefix}.location.outsideAmsterdam invalid`);
    if (Object.prototype.hasOwnProperty.call(s.location, "latitude")) {
      assert(isNullableNumber(s.location.latitude), `${prefix}.location.latitude invalid`);
    }
    if (Object.prototype.hasOwnProperty.call(s.location, "longitude")) {
      assert(isNullableNumber(s.location.longitude), `${prefix}.location.longitude invalid`);
    }

    // Taxonomy
    for (const k of taxDef.required) {
      assert(Object.prototype.hasOwnProperty.call(s.taxonomy, k), `${prefix}.taxonomy missing ${k}`);
      assert(isNullableString(s.taxonomy[k]), `${prefix}.taxonomy.${k} invalid`);
    }
    for (const k of Object.keys(s.taxonomy)) {
      assert(Object.prototype.hasOwnProperty.call(taxDef.properties, k), `${prefix}.taxonomy unexpected ${k}`);
    }

    // Camera
    for (const k of camDef.required) {
      assert(Object.prototype.hasOwnProperty.call(s.camera, k), `${prefix}.camera missing ${k}`);
    }
    for (const k of Object.keys(s.camera)) {
      assert(Object.prototype.hasOwnProperty.call(camDef.properties, k), `${prefix}.camera unexpected ${k}`);
    }
    assert(camDef.properties.profile.enum.includes(s.camera.profile), `${prefix}.camera.profile invalid`);
    assert(isNullableString(s.camera.cameraModel), `${prefix}.camera.cameraModel invalid`);
    assert(isNullableString(s.camera.lensModel), `${prefix}.camera.lensModel invalid`);
    assert(
      s.camera.focalLength35mm === null || (Number.isInteger(s.camera.focalLength35mm) && s.camera.focalLength35mm >= 1),
      `${prefix}.camera.focalLength35mm invalid`
    );
    assert(
      s.camera.digitalZoomRatio === null || (typeof s.camera.digitalZoomRatio === "number" && s.camera.digitalZoomRatio >= 0),
      `${prefix}.camera.digitalZoomRatio invalid`
    );

    // Framing
    for (const k of frameDef.required) {
      assert(Object.prototype.hasOwnProperty.call(s.framing, k), `${prefix}.framing missing ${k}`);
    }
    for (const k of Object.keys(s.framing)) {
      assert(Object.prototype.hasOwnProperty.call(frameDef.properties, k), `${prefix}.framing unexpected ${k}`);
    }
    assert(frameDef.properties.aspectRatio.enum.includes(s.framing.aspectRatio), `${prefix}.framing.aspectRatio invalid`);
    assert(typeof s.framing.rotationDegrees === "number" && s.framing.rotationDegrees >= -15 && s.framing.rotationDegrees <= 15, `${prefix}.framing.rotationDegrees invalid`);
    assert(Number.isInteger(s.framing.effectiveLongEdgePx) && s.framing.effectiveLongEdgePx >= 1, `${prefix}.framing.effectiveLongEdgePx invalid`);
    assert(typeof s.framing.belowResolutionFloor === "boolean", `${prefix}.framing.belowResolutionFloor invalid`);

    // Images
    for (const k of imgDef.required) {
      assert(Object.prototype.hasOwnProperty.call(s.images, k), `${prefix}.images missing ${k}`);
    }
    for (const k of Object.keys(s.images)) {
      assert(Object.prototype.hasOwnProperty.call(imgDef.properties, k), `${prefix}.images unexpected ${k}`);
    }
    assert(typeof s.images.master === "string" && s.images.master.length > 0, `${prefix}.images.master invalid`);
    assert(typeof s.images.w1600 === "string" && s.images.w1600.length > 0, `${prefix}.images.w1600 invalid`);
    assert(typeof s.images.w800 === "string" && s.images.w800.length > 0, `${prefix}.images.w800 invalid`);
    assert(Number.isInteger(s.images.width) && s.images.width >= 1, `${prefix}.images.width invalid`);
    assert(Number.isInteger(s.images.height) && s.images.height >= 1, `${prefix}.images.height invalid`);

    // Optional ML metadata
    if (Object.prototype.hasOwnProperty.call(s, "ml") && s.ml !== null) {
      const mlDef = specDef.properties.ml;
      const mlAllowed = new Set(Object.keys(mlDef.properties));
      assert(s.ml && typeof s.ml === "object" && !Array.isArray(s.ml), `${prefix}.ml must be an object or null`);
      for (const k of mlDef.required) {
        assert(Object.prototype.hasOwnProperty.call(s.ml, k), `${prefix}.ml missing ${k}`);
      }
      for (const k of Object.keys(s.ml)) {
        assert(mlAllowed.has(k), `${prefix}.ml unexpected ${k}`);
      }
      for (const srcKey of ["bagOriginSource", "bagColorSource", "bikeBrandSource"]) {
        assert(s.ml[srcKey] === null || LABEL_SOURCES.has(s.ml[srcKey]), `${prefix}.ml.${srcKey} invalid`);
      }
      assert(isNullableUnitNumber(s.ml.bagOriginConfidence), `${prefix}.ml.bagOriginConfidence invalid`);
      assert(
        s.ml.dominantColorHex === null || (typeof s.ml.dominantColorHex === "string" && /^#[0-9a-fA-F]{6}$/.test(s.ml.dominantColorHex)),
        `${prefix}.ml.dominantColorHex invalid`
      );
      assert(isNullableUnitNumber(s.ml.embeddingX), `${prefix}.ml.embeddingX invalid`);
      assert(isNullableUnitNumber(s.ml.embeddingY), `${prefix}.ml.embeddingY invalid`);
      assert(
        Array.isArray(s.ml.ocrTokens) && s.ml.ocrTokens.every((tok) => typeof tok === "string"),
        `${prefix}.ml.ocrTokens invalid`
      );
    }
  }
}

export function validateBundleFile(targetPath = defaultSpecimensPath) {
  const schema = JSON.parse(fs.readFileSync(schemaPath, "utf8"));
  const data = JSON.parse(fs.readFileSync(targetPath, "utf8"));
  validateBundleObject(data, schema);
  return data;
}

if (process.argv[1] && path.resolve(process.argv[1]) === path.resolve(fileURLToPath(import.meta.url))) {
  const target = process.argv[2] ? path.resolve(process.argv[2]) : defaultSpecimensPath;
  const validated = validateBundleFile(target);
  console.log(`Bundle valid (${validated.specimens.length} specimens): ${target}`);
}
