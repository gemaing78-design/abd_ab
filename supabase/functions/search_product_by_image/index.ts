import { createClient } from "npm:@supabase/supabase-js@2";
import "@supabase/functions-js/edge-runtime.d.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL");
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
const JINA_API_KEY = Deno.env.get("JINA_API_KEY");

if (!SUPABASE_URL) throw new Error("Missing SUPABASE_URL");
if (!SUPABASE_SERVICE_ROLE_KEY) {
  throw new Error("Missing SUPABASE_SERVICE_ROLE_KEY");
}
if (!JINA_API_KEY) throw new Error("Missing JINA_API_KEY");

const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

const JINA_EMBEDDINGS_URL = "https://api.jina.ai/v1/embeddings";
const JINA_MODEL = "jina-clip-v2";
const EMBEDDING_DIMENSIONS = 512;

const DEFAULT_LIMIT = 6;
const MAX_LIMIT = 12;
const MAX_IMAGE_VARIANTS = 8;
const DEFAULT_MIN_SIMILARITY = 0.55;
const DEFAULT_IMAGE_MIME_TYPE = "image/png";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

type SearchMatchRow = {
  product_id: string;
  media_key: string | null;
  media_url: string;
  file_name: string | null;
  similarity: number;
  distance: number;
  product_title: string | null;
  category: string | null;
  sale_price: number | null;
  product_code: string | null;
};

type SearchMatchWithVariant = SearchMatchRow & {
  matched_variant: string;
  matched_variant_index: number;
};

type JinaEmbeddingRow = {
  index: number;
  embedding: number[];
};

type JinaEmbeddingsResponse = {
  data?: JinaEmbeddingRow[];
  model?: string;
};

type ImageVariantInput = {
  label: string;
  base64?: string;
  imageUrl?: string;
  mimeType?: string;
};

type QueryEmbeddingVariant = {
  label: string;
  index: number;
  embedding: number[];
};

function json(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: corsHeaders,
  });
}

function clampInt(
  value: unknown,
  fallback: number,
  min: number,
  max: number,
): number {
  const parsed = Number(value);
  if (!Number.isFinite(parsed)) return fallback;
  return Math.min(max, Math.max(min, Math.trunc(parsed)));
}

function clampFloat(
  value: unknown,
  fallback: number,
  min: number,
  max: number,
): number {
  const parsed = Number(value);
  if (!Number.isFinite(parsed)) return fallback;
  return Math.min(max, Math.max(min, parsed));
}

function cleanString(value: unknown): string {
  if (typeof value !== "string") return "";
  return value.trim();
}

function normalizeImageBase64(value?: string): string | undefined {
  if (!value) return undefined;

  const trimmed = value.trim();
  if (!trimmed) return undefined;

  if (trimmed.startsWith("data:")) {
    const commaIndex = trimmed.indexOf(",");
    if (commaIndex >= 0) {
      return trimmed.slice(commaIndex + 1).trim();
    }
  }

  return trimmed;
}

function toDataUrl(base64: string, mimeType?: string): string {
  const safeMimeType =
    typeof mimeType === "string" && mimeType.trim().length > 0
      ? mimeType.trim()
      : DEFAULT_IMAGE_MIME_TYPE;

  return `data:${safeMimeType};base64,${base64}`;
}

function parseImageVariants(body: Record<string, unknown>): ImageVariantInput[] {
  const variants: ImageVariantInput[] = [];

  const imageUrl = cleanString(body.image_url);
  const imageBase64 = cleanString(body.image_base64);
  const imageMimeType = cleanString(body.image_mime_type) ||
    DEFAULT_IMAGE_MIME_TYPE;

  if (imageBase64.length > 0) {
    variants.push({
      label: "original",
      base64: imageBase64,
      mimeType: imageMimeType,
    });
  } else if (imageUrl.length > 0) {
    variants.push({
      label: "original_url",
      imageUrl,
      mimeType: imageMimeType,
    });
  }

  const rawBase64Variants = body.image_variants_base64;
  if (Array.isArray(rawBase64Variants)) {
    for (let i = 0; i < rawBase64Variants.length; i++) {
      const item = rawBase64Variants[i];
      if (typeof item !== "string") continue;

      const value = cleanString(item);
      if (!value) continue;

      variants.push({
        label: `variant_${i + 1}`,
        base64: value,
        mimeType: imageMimeType,
      });
    }
  }

  const rawVariants = body.image_variants;
  if (Array.isArray(rawVariants)) {
    for (let i = 0; i < rawVariants.length; i++) {
      const item = rawVariants[i];
      if (!item || typeof item !== "object" || Array.isArray(item)) continue;

      const row = item as Record<string, unknown>;

      const label = cleanString(row.label) || `smart_crop_${i + 1}`;
      const base64 = cleanString(row.base64 || row.image_base64);
      const variantUrl = cleanString(row.image_url || row.url);
      const mimeType = cleanString(row.mime_type || row.image_mime_type) ||
        imageMimeType;

      if (base64.length > 0) {
        variants.push({
          label,
          base64,
          mimeType,
        });
      } else if (variantUrl.length > 0) {
        variants.push({
          label,
          imageUrl: variantUrl,
          mimeType,
        });
      }
    }
  }

  const deduped: ImageVariantInput[] = [];
  const seen = new Set<string>();

  for (const variant of variants) {
    const normalizedBase64 = normalizeImageBase64(variant.base64);
    const normalizedUrl = cleanString(variant.imageUrl);
    const key = normalizedBase64
      ? `b64:${normalizedBase64.length}:${normalizedBase64.slice(0, 80)}`
      : `url:${normalizedUrl}`;

    if (!normalizedBase64 && !normalizedUrl) continue;
    if (seen.has(key)) continue;

    seen.add(key);

    deduped.push({
      label: variant.label,
      base64: normalizedBase64,
      imageUrl: normalizedUrl || undefined,
      mimeType: variant.mimeType || DEFAULT_IMAGE_MIME_TYPE,
    });

    if (deduped.length >= MAX_IMAGE_VARIANTS) break;
  }

  return deduped;
}

async function buildQueryEmbeddings(
  variants: ImageVariantInput[],
): Promise<QueryEmbeddingVariant[]> {
  if (variants.length === 0) {
    throw new Error("Provide image_url, image_base64, or image_variants");
  }

  const input = variants.map((variant) => {
    const normalizedBase64 = normalizeImageBase64(variant.base64);

    if (normalizedBase64 && normalizedBase64.length > 0) {
      return {
        image: toDataUrl(normalizedBase64, variant.mimeType),
      };
    }

    if (variant.imageUrl && variant.imageUrl.trim().length > 0) {
      return {
        image: variant.imageUrl.trim(),
      };
    }

    throw new Error(`Invalid image variant: ${variant.label}`);
  });

  const requestBody = {
    model: JINA_MODEL,
    dimensions: EMBEDDING_DIMENSIONS,
    normalized: true,
    embedding_type: "float",
    input,
  };

  console.log("Jina request payload prepared", {
    variants_count: variants.length,
    labels: variants.map((e) => e.label),
    base64_lengths: variants.map((e) => e.base64?.length ?? 0),
    url_lengths: variants.map((e) => e.imageUrl?.length ?? 0),
  });

  const response = await fetch(JINA_EMBEDDINGS_URL, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${JINA_API_KEY}`,
    },
    body: JSON.stringify(requestBody),
  });

  const rawText = await response.text();
  console.log("Jina response status", response.status);

  if (!response.ok) {
    throw new Error(`Jina API failed (${response.status}): ${rawText}`);
  }

  let parsed: JinaEmbeddingsResponse;
  try {
    parsed = JSON.parse(rawText) as JinaEmbeddingsResponse;
  } catch (err) {
    throw new Error(
      `Invalid JSON from Jina API: ${
        err instanceof Error ? err.message : String(err)
      } | raw: ${rawText}`,
    );
  }

  if (!Array.isArray(parsed.data) || parsed.data.length === 0) {
    throw new Error(`Jina API returned no embedding data | raw: ${rawText}`);
  }

  const embeddings: QueryEmbeddingVariant[] = [];

  for (const row of parsed.data) {
    const index = Number(row.index);

    if (!Number.isInteger(index) || index < 0 || index >= variants.length) {
      continue;
    }

    const embedding = row.embedding;

    if (!Array.isArray(embedding)) {
      throw new Error(`Jina API returned invalid embedding | raw: ${rawText}`);
    }

    if (embedding.length !== EMBEDDING_DIMENSIONS) {
      throw new Error(`Invalid embedding dimensions: ${embedding.length}`);
    }

    embeddings.push({
      label: variants[index].label,
      index,
      embedding,
    });
  }

  embeddings.sort((a, b) => a.index - b.index);

  if (embeddings.length === 0) {
    throw new Error(`Jina API returned no usable embeddings | raw: ${rawText}`);
  }

  return embeddings;
}

async function searchMatches(
  embedding: number[],
  limit: number,
  minSimilarity: number,
): Promise<SearchMatchRow[]> {
  console.log("Calling RPC match_product_image_embeddings", {
    embedding_length: embedding.length,
    limit,
    minSimilarity,
  });

  const { data, error } = await supabase.rpc("match_product_image_embeddings", {
    p_embedding: embedding,
    p_match_count: limit,
    p_min_similarity: minSimilarity,
  });

  if (error) {
    throw new Error(`Search RPC failed: ${error.message}`);
  }

  if (!Array.isArray(data)) {
    console.log("RPC returned non-array data", data);
    return [];
  }

  return data as SearchMatchRow[];
}

function matchDedupeKey(row: SearchMatchRow): string {
  const productId = cleanString(row.product_id);
  const mediaKey = cleanString(row.media_key);
  const mediaUrl = cleanString(row.media_url);
  const productCode = cleanString(row.product_code);

  return [
    productId || "unknown_product",
    mediaKey || mediaUrl || productCode || "unknown_media",
  ].join("::");
}

function sortAndDedupeMatches(
  rows: SearchMatchWithVariant[],
  limit: number,
): SearchMatchWithVariant[] {
  const bestByKey = new Map<string, SearchMatchWithVariant>();

  for (const row of rows) {
    const key = matchDedupeKey(row);
    const existing = bestByKey.get(key);

    if (!existing || Number(row.similarity) > Number(existing.similarity)) {
      bestByKey.set(key, row);
    }
  }

  return Array.from(bestByKey.values())
    .sort((a, b) => {
      const similarityDiff = Number(b.similarity) - Number(a.similarity);
      if (similarityDiff !== 0) return similarityDiff;

      return Number(a.distance) - Number(b.distance);
    })
    .slice(0, limit);
}

async function searchAllVariants(params: {
  embeddings: QueryEmbeddingVariant[];
  limit: number;
  minSimilarity: number;
}): Promise<SearchMatchWithVariant[]> {
  const collected: SearchMatchWithVariant[] = [];

  const perVariantLimit = Math.min(
    MAX_LIMIT,
    Math.max(params.limit, params.limit * 2),
  );

  for (const variant of params.embeddings) {
    console.log("Searching variant", {
      label: variant.label,
      index: variant.index,
      perVariantLimit,
    });

    const matches = await searchMatches(
      variant.embedding,
      perVariantLimit,
      params.minSimilarity,
    );

    for (const match of matches) {
      collected.push({
        ...match,
        matched_variant: variant.label,
        matched_variant_index: variant.index,
      });
    }
  }

  return sortAndDedupeMatches(collected, params.limit);
}

Deno.serve(async (req: Request) => {
  let stage = "start";

  try {
    if (req.method === "OPTIONS") {
      return new Response("ok", {
        status: 200,
        headers: corsHeaders,
      });
    }

    stage = "method_check";

    if (req.method !== "POST") {
      return json(
        {
          ok: false,
          stage,
          error: "Method not allowed. Use POST.",
        },
        405,
      );
    }

    stage = "parse_body";

    const body = (await req.json().catch(() => ({}))) as Record<
      string,
      unknown
    >;

    const limit = clampInt(body.limit, DEFAULT_LIMIT, 1, MAX_LIMIT);

    const minSimilarity = clampFloat(
      body.min_similarity,
      DEFAULT_MIN_SIMILARITY,
      0.0,
      1.0,
    );

    const variants = parseImageVariants(body);

    console.log("Request received", {
      variants_count: variants.length,
      variant_labels: variants.map((e) => e.label),
      limit,
      minSimilarity,
    });

    stage = "build_query_embeddings";

    const embeddings = await buildQueryEmbeddings(variants);

    stage = "search_matches";

    const matches = await searchAllVariants({
      embeddings,
      limit,
      minSimilarity,
    });

    stage = "done";

    return json({
      ok: true,
      stage,
      model: JINA_MODEL,
      dimensions: EMBEDDING_DIMENSIONS,
      limit,
      min_similarity: minSimilarity,
      variants_count: variants.length,
      searched_variants: embeddings.map((e) => ({
        label: e.label,
        index: e.index,
      })),
      matches_count: matches.length,
      matches,
    });
  } catch (err) {
    console.error("search_product_by_image error", {
      stage,
      error: err instanceof Error ? err.message : String(err),
      stack: err instanceof Error ? err.stack : null,
    });

    return json(
      {
        ok: false,
        stage,
        error: err instanceof Error ? err.message : String(err),
        stack: err instanceof Error ? err.stack : null,
      },
      500,
    );
  }
});