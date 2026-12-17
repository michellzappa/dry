import { z } from "zod";

export const GPSPolicySchema = z.enum([
  "coarsen10m",
  "coarsen150m",
  "buurtCentroid",
  "exact",
  "omit",
]);

export const CameraProfileSchema = z.enum([
  "iphone15Pro5x",
  "iphoneAir2x",
  "other",
]);

export const AspectRatioSchema = z.enum(["4:5", "1:1", "3:4"]);

export const BundleLocationSchema = z
  .object({
    buurtCode: z.string().nullable(),
    buurtName: z.string().nullable(),
    wijkName: z.string().nullable(),
    stadsdeelName: z.string().nullable(),
    outsideAmsterdam: z.boolean(),
    latitude: z.number().min(-90).max(90).nullable().optional(),
    longitude: z.number().min(-180).max(180).nullable().optional(),
  })
  .strict();

export const BundleTaxonomySchema = z
  .object({
    bikeBrand: z.string().nullable(),
    bagOrigin: z.string().nullable(),
    bagType: z.string().nullable(),
    bagColor: z.string().nullable(),
    integrity: z.string().nullable(),
    bikeState: z.string().nullable().optional(),
    saddleFacing: z.string().nullable().optional(),
  })
  .strict();

export const BundleCameraSchema = z
  .object({
    profile: CameraProfileSchema,
    cameraModel: z.string().nullable(),
    lensModel: z.string().nullable(),
    focalLength35mm: z.number().int().min(1).nullable(),
    digitalZoomRatio: z.number().min(0).nullable(),
  })
  .strict();

export const BundleFramingSchema = z
  .object({
    aspectRatio: AspectRatioSchema,
    rotationDegrees: z.number().min(-15).max(15),
    effectiveLongEdgePx: z.number().int().min(1),
    belowResolutionFloor: z.boolean(),
  })
  .strict();

export const BundleImagesSchema = z
  .object({
    master: z.string().min(1),
    w1600: z.string().min(1),
    w800: z.string().min(1),
    width: z.number().int().min(1),
    height: z.number().int().min(1),
  })
  .strict();

export const BundleLabelSourceSchema = z.enum(["human", "model"]);

export const BundleMLNeighborSchema = z
  .object({
    specimenId: z.string().uuid(),
    similarity: z.number().min(0).max(1),
    bagOrigin: z.string().min(1),
  })
  .strict();

export const BundleMLSummarySchema = z
  .object({
    modelName: z.string().min(1),
    scannedCount: z.number().int().min(0),
    handLabeledBagOriginCount: z.number().int().min(0),
    modelClassifiedBagOriginCount: z.number().int().min(0),
    modelClassifiedBagColorCount: z.number().int().min(0),
    modelClassifiedBikeBrandCount: z.number().int().min(0),
    distinctBagBrandsTrained: z.number().int().min(0),
    leaveOneOutEvaluatedCount: z.number().int().min(0),
    leaveOneOutCorrectCount: z.number().int().min(0),
    leaveOneOutAccuracy: z.number().min(0).max(1).nullable(),
    exemplarSpecimenId: z.string().uuid().nullable(),
    exemplarNeighbors: z.array(BundleMLNeighborSchema),
  })
  .strict();

export const BundleSpecimenMLSchema = z
  .object({
    bagOriginSource: BundleLabelSourceSchema.nullable(),
    bagOriginConfidence: z.number().min(0).max(1).nullable(),
    bagColorSource: BundleLabelSourceSchema.nullable(),
    bikeBrandSource: BundleLabelSourceSchema.nullable(),
    saddleFacingSource: BundleLabelSourceSchema.nullable().optional(),
    dominantColorHex: z
      .string()
      .regex(/^#[0-9a-fA-F]{6}$/)
      .nullable(),
    embeddingX: z.number().min(0).max(1).nullable(),
    embeddingY: z.number().min(0).max(1).nullable(),
    subjectFrameCoverage: z.number().min(0).max(1).nullable().optional(),
    ocrTokens: z.array(z.string()),
    gridReady: z.boolean().optional(),
  })
  .strict();

export const BundleSpecimenSchema = z
  .object({
    id: z.string().uuid(),
    slug: z.string().regex(/^[a-z0-9-]+$/),
    capturedAt: z.string().datetime({ offset: true }),
    curatedAt: z.string().datetime({ offset: true }),
    location: BundleLocationSchema,
    taxonomy: BundleTaxonomySchema,
    camera: BundleCameraSchema,
    framing: BundleFramingSchema,
    images: BundleImagesSchema,
    captureCount: z.number().int().min(1),
    notes: z.string().nullable().optional(),
    ml: BundleSpecimenMLSchema.nullable().optional(),
  })
  .strict();

export const WebBundleSchema = z
  .object({
    schemaVersion: z.literal(1),
    exportedAt: z.string().datetime({ offset: true }),
    taxonomyVersion: z.number().int().min(1),
    gpsPolicy: GPSPolicySchema,
    mlSummary: BundleMLSummarySchema.nullable().optional(),
    specimens: z.array(BundleSpecimenSchema),
  })
  .strict();

export const TaxonomyOptionSchema = z.object({
  id: z.string().min(1),
  label: z.string().min(1),
});

export const AspectRatioOptionSchema = z.object({
  id: z.string().min(1),
  label: z.string().min(1),
  widthRatio: z.number(),
  heightRatio: z.number(),
});

export const TaxonomyCatalogSchema = z.object({
  version: z.number().int().min(1),
  bagOrigin: z.array(TaxonomyOptionSchema),
  bagType: z.array(TaxonomyOptionSchema),
  bagColor: z.array(TaxonomyOptionSchema),
  bikeBrand: z.array(TaxonomyOptionSchema),
  integrity: z.array(TaxonomyOptionSchema),
  bikeState: z.array(TaxonomyOptionSchema).optional(),
  saddleFacing: z.array(TaxonomyOptionSchema).optional(),
  cameraProfile: z.array(TaxonomyOptionSchema),
  aspectRatios: z.array(AspectRatioOptionSchema),
});

export type WebBundle = z.infer<typeof WebBundleSchema>;
export type BundleSpecimen = z.infer<typeof BundleSpecimenSchema>;
export type BundleSpecimenML = z.infer<typeof BundleSpecimenMLSchema>;
export type BundleMLSummary = z.infer<typeof BundleMLSummarySchema>;
export type BundleMLNeighbor = z.infer<typeof BundleMLNeighborSchema>;
export type TaxonomyOption = z.infer<typeof TaxonomyOptionSchema>;
export type TaxonomyCatalog = z.infer<typeof TaxonomyCatalogSchema>;
