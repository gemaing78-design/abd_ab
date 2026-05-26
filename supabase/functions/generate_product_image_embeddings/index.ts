import { createClient } from "npm:@supabase/supabase-js@2";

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

const DEFAULT_PRODUCTS_TABLE = "products";
const DEFAULT_BATCH_SIZE = 100;
const MAX_BATCH_SIZE = 500;

/*
  مهم:
  نخليها 1 حتى لا نرسل هواية صور مرة وحدة لـ Jina.
  هذا يقلل خطأ 429 Token rate limit.
*/
const JINA_INPUT_CHUNK_SIZE = 1;

const DEFAULT_REQUEST_DELAY_MS = 3500;
const MAX_REQUEST_DELAY_MS = 20000;
const MAX_JINA_RETRIES = 4;
const MAX_FAILED_REPORTS = 150;

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

type ProductRow = {
  id: string | number;
  title?: string | null;
  product_code?: string | null;
  sku?: string | null;
  media_items?: unknown;
  image_urls?: unknown;
  image_url?: string | null;
  media_url?: string | null;
  is_available?: boolean | null;
  stock_qty?: number | string | null;
  available_qty?: number | string | null;
};

type MediaCandidate = {
  mediaKey: string;
  mediaUrl: string;
  fileName: string | null;
};

type EmbeddedCandidate = {
  candidate: MediaCandidate;
  embedding: number[];
};

type JinaEmbeddingRow = {
  index: number;
  embedding: number[];
};

type JinaEmbeddingsResponse = {
  data?: JinaEmbeddingRow[];
  model?: string;
};

type RebuildSummary = {
  total_products_loaded: number;
  products_processed: number;
  products_skipped_no_images: number;
  images_found: number;
  images_embedded: number;
  images_failed: number;
  jina_retries: number;
  jina_rate_limit_retries: number;
  failed_products: Array<Record<string, unknown>>;
};

function json(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: corsHeaders,
  });
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function cleanString(value: unknown): string {
  if (value == null) return "";
  return String(value).trim();
}

function toBool(value: unknown): boolean {
  if (value == null) return false;
  if (typeof value === "boolean") return value;
  if (typeof value === "number") return value !== 0;

  const text = String(value).trim().toLowerCase();
  return text === "true" || text === "1" || text === "yes";
}

function toNumber(value: unknown, fallback = 0): number {
  if (typeof value === "number" && Number.isFinite(value)) return value;

  const parsed = Number(String(value ?? "").replaceAll(",", "").trim());
  if (!Number.isFinite(parsed)) return fallback;

  return parsed;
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

function toMapList(value: unknown): Record<string, unknown>[] {
  if (!Array.isArray(value)) return [];

  return value
    .filter((item) => item && typeof item === "object" && !Array.isArray(item))
    .map((item) => ({ ...(item as Record<string, unknown>) }));
}

function toStringList(value: unknown): string[] {
  if (!Array.isArray(value)) return [];

  return value
    .map((item) => cleanString(item))
    .filter((item) => item.length > 0);
}

function firstNonEmpty(values: unknown[]): string {
  for (const value of values) {
    const text = cleanString(value);
    if (text.length > 0) return text;
  }

  return "";
}

function extractFileNameFromUrl(url: string): string {
  try {
    const pathname = new URL(url).pathname;
    const last = pathname.split("/").pop() ?? "";
    return decodeURIComponent(last);
  } catch {
    const raw = url.split("?")[0].split("#")[0];
    const last = raw.split("/").pop() ?? "";

    try {
      return decodeURIComponent(last);
    } catch {
      return last;
    }
  }
}

function vectorToLiteral(values: number[]): string {
  return `[${values.join(",")}]`;
}

function normalizeDedupeUrl(url: string): string {
  return url.trim().split("#")[0];
}

function pushFailure(
  summary: RebuildSummary,
  item: Record<string, unknown>,
): void {
  if (summary.failed_products.length < MAX_FAILED_REPORTS) {
    summary.failed_products.push(item);
  }
}

function chunkArray<T>(items: T[], size: number): T[][] {
  const chunks: T[][] = [];

  for (let i = 0; i < items.length; i += size) {
    chunks.push(items.slice(i, i + size));
  }

  return chunks;
}

function isRateLimitError(error: unknown): boolean {
  const text = error instanceof Error ? error.message : String(error);
  const lower = text.toLowerCase();

  return (
    text.includes("429") ||
    lower.includes("rate limit") ||
    lower.includes("rate_token_limit_exceeded") ||
    lower.includes("token rate limit")
  );
}

function collectMediaCandidates(product: ProductRow): MediaCandidate[] {
  const productId = cleanString(product.id);
  const mediaItems = toMapList(product.media_items);

  const results: MediaCandidate[] = [];
  const seen = new Set<string>();

  function addCandidate(params: {
    mediaKey: string;
    mediaUrl: string;
    fileName?: string | null;
  }) {
    const mediaUrl = cleanString(params.mediaUrl);
    if (!mediaUrl) return;

    const mediaKey = cleanString(params.mediaKey) ||
      `${productId}_image_${results.length}`;

    const normalizedUrl = normalizeDedupeUrl(mediaUrl);
    const dedupeKey = normalizedUrl || `${mediaKey}::${mediaUrl}`;

    if (seen.has(dedupeKey)) return;
    seen.add(dedupeKey);

    const fileName = firstNonEmpty([
      params.fileName,
      extractFileNameFromUrl(mediaUrl),
      mediaKey,
    ]);

    results.push({
      mediaKey,
      mediaUrl,
      fileName: fileName || null,
    });
  }

  for (let index = 0; index < mediaItems.length; index++) {
    const item = mediaItems[index];

    const isVideo = toBool(item["is_video"]) ||
      cleanString(item["type"]).toLowerCase().startsWith("video") ||
      cleanString(item["mime_type"]).toLowerCase().startsWith("video/");

    if (isVideo) continue;

    const mediaUrl = firstNonEmpty([
      item["media_url"],
      item["image_url"],
      item["url"],
      item["public_url"],
      item["download_url"],
    ]);

    if (!mediaUrl) continue;

    const mediaKey = firstNonEmpty([
      item["id"],
      item["media_key"],
      item["media_code"],
      item["product_code"],
      item["code"],
      item["sku"],
      item["storage_path"],
      item["file_name"],
      `${productId}_${index}`,
      mediaUrl,
    ]);

    const fileName = firstNonEmpty([
      item["file_name"],
      item["name"],
      item["label"],
      item["alt"],
      extractFileNameFromUrl(mediaUrl),
    ]);

    addCandidate({
      mediaKey,
      mediaUrl,
      fileName: fileName || null,
    });
  }

  if (results.length > 0) {
    return results;
  }

  const imageUrls = toStringList(product.image_urls);
  const directImage = cleanString(product.image_url);
  const directMedia = cleanString(product.media_url);

  const fallbackUrls = [
    ...imageUrls,
    ...(directImage ? [directImage] : []),
    ...(directMedia ? [directMedia] : []),
  ];

  for (let index = 0; index < fallbackUrls.length; index++) {
    const mediaUrl = cleanString(fallbackUrls[index]);
    if (!mediaUrl) continue;

    const mediaKey = firstNonEmpty([
      product.product_code,
      product.sku,
      `${productId}_fallback_${index}`,
    ]);

    addCandidate({
      mediaKey,
      mediaUrl,
      fileName: extractFileNameFromUrl(mediaUrl) || null,
    });
  }

  return results;
}

function parseJinaResponseEmbeddingRows(
  rawText: string,
  expectedCount: number,
): Map<number, number[]> {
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

  const rowsByIndex = new Map<number, number[]>();

  for (const row of parsed.data) {
    const index = Number(row.index);

    if (!Number.isInteger(index) || index < 0 || index >= expectedCount) {
      continue;
    }

    const embedding = row.embedding;

    if (!Array.isArray(embedding)) {
      throw new Error(`Jina API returned invalid embedding | raw: ${rawText}`);
    }

    if (embedding.length !== EMBEDDING_DIMENSIONS) {
      throw new Error(`Invalid embedding dimensions: ${embedding.length}`);
    }

    rowsByIndex.set(index, embedding);
  }

  if (rowsByIndex.size === 0) {
    throw new Error(`Jina API returned no usable embeddings | raw: ${rawText}`);
  }

  return rowsByIndex;
}

async function buildImageEmbeddingsBatch(
  candidates: MediaCandidate[],
): Promise<EmbeddedCandidate[]> {
  if (candidates.length === 0) return [];

  const response = await fetch(JINA_EMBEDDINGS_URL, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${JINA_API_KEY}`,
    },
    body: JSON.stringify({
      model: JINA_MODEL,
      dimensions: EMBEDDING_DIMENSIONS,
      normalized: true,
      embedding_type: "float",
      input: candidates.map((candidate) => ({
        image: candidate.mediaUrl,
      })),
    }),
  });

  const rawText = await response.text();

  if (!response.ok) {
    throw new Error(`Jina API failed (${response.status}): ${rawText}`);
  }

  const rowsByIndex = parseJinaResponseEmbeddingRows(
    rawText,
    candidates.length,
  );

  const embedded: EmbeddedCandidate[] = [];

  for (let index = 0; index < candidates.length; index++) {
    const embedding = rowsByIndex.get(index);

    if (!embedding) {
      throw new Error(
        `Jina API missed embedding for image index ${index}: ${candidates[index].mediaUrl}`,
      );
    }

    embedded.push({
      candidate: candidates[index],
      embedding,
    });
  }

  return embedded;
}

async function buildImageEmbeddingsBatchWithRetry(params: {
  candidates: MediaCandidate[];
  requestDelayMs: number;
  summary: RebuildSummary;
}): Promise<EmbeddedCandidate[]> {
  let lastError: unknown = null;

  for (let attempt = 0; attempt <= MAX_JINA_RETRIES; attempt++) {
    if (attempt > 0) {
      params.summary.jina_retries += 1;

      const rateLimited = isRateLimitError(lastError);
      if (rateLimited) {
        params.summary.jina_rate_limit_retries += 1;
      }

      const waitMs = rateLimited
        ? Math.min(
            MAX_REQUEST_DELAY_MS,
            params.requestDelayMs + attempt * 5000,
          )
        : Math.min(
            MAX_REQUEST_DELAY_MS,
            params.requestDelayMs + attempt * 1500,
          );

      console.log("Retrying Jina request", {
        attempt,
        waitMs,
        rateLimited,
      });

      await sleep(waitMs);
    }

    try {
      return await buildImageEmbeddingsBatch(params.candidates);
    } catch (err) {
      lastError = err;

      if (attempt >= MAX_JINA_RETRIES) {
        throw err;
      }

      if (!isRateLimitError(err)) {
        /*
          إذا الخطأ مو rate limit، نخلي محاولة ثانية/ثالثة فقط.
          بعض روابط الصور تفشل مؤقتاً، فإعادة المحاولة تفيد.
        */
        continue;
      }
    }
  }

  throw lastError instanceof Error ? lastError : new Error(String(lastError));
}

async function fetchProducts(params: {
  productsTable: string;
  onlyAvailable: boolean;
  productId?: string;
  productIds?: string[];
  batchSize: number;
}): Promise<ProductRow[]> {
  const { productsTable, onlyAvailable, productId, productIds, batchSize } =
    params;

  const filterAvailable = (rows: ProductRow[]) => {
    if (!onlyAvailable) return rows;

    return rows.filter((row) => {
      const isAvailable = row.is_available === true;
      const stockQty = toNumber(row.stock_qty ?? row.available_qty ?? 0);
      return isAvailable || stockQty > 0;
    });
  };

  if (productId || (productIds && productIds.length > 0)) {
    let query = supabase.from(productsTable).select("*");

    if (productId) {
      query = query.eq("id", productId);
    } else if (productIds && productIds.length > 0) {
      query = query.in("id", productIds);
    }

    const { data, error } = await query;

    if (error) {
      throw new Error(`Fetch products failed: ${error.message}`);
    }

    const rows = Array.isArray(data) ? (data as ProductRow[]) : [];
    return filterAvailable(rows);
  }

  const allRows: ProductRow[] = [];
  let from = 0;

  while (true) {
    const to = from + batchSize - 1;

    const { data, error } = await supabase
      .from(productsTable)
      .select("*")
      .range(from, to);

    if (error) {
      throw new Error(`Fetch products failed: ${error.message}`);
    }

    const rows = Array.isArray(data) ? (data as ProductRow[]) : [];
    if (rows.length === 0) break;

    allRows.push(...filterAvailable(rows));

    if (rows.length < batchSize) break;
    from += batchSize;
  }

  return allRows;
}

async function embedCandidatesWithFallback(params: {
  productId: string;
  candidates: MediaCandidate[];
  summary: RebuildSummary;
  requestDelayMs: number;
}): Promise<Record<string, unknown>[]> {
  const rowsToInsert: Record<string, unknown>[] = [];
  const chunks = chunkArray(params.candidates, JINA_INPUT_CHUNK_SIZE);

  for (let chunkIndex = 0; chunkIndex < chunks.length; chunkIndex++) {
    const chunk = chunks[chunkIndex];

    if (chunkIndex > 0 && params.requestDelayMs > 0) {
      await sleep(params.requestDelayMs);
    }

    try {
      const embeddedRows = await buildImageEmbeddingsBatchWithRetry({
        candidates: chunk,
        requestDelayMs: params.requestDelayMs,
        summary: params.summary,
      });

      for (const row of embeddedRows) {
        rowsToInsert.push({
          product_id: params.productId,
          media_key: row.candidate.mediaKey,
          media_url: row.candidate.mediaUrl,
          file_name: row.candidate.fileName,
          embedding: vectorToLiteral(row.embedding),
        });
      }
    } catch (batchErr) {
      console.log("Embedding failed for chunk, trying single fallback", {
        product_id: params.productId,
        chunk_size: chunk.length,
        error: batchErr instanceof Error ? batchErr.message : String(batchErr),
      });

      for (let i = 0; i < chunk.length; i++) {
        const candidate = chunk[i];

        if (i > 0 && params.requestDelayMs > 0) {
          await sleep(params.requestDelayMs);
        }

        try {
          const singleEmbedded = await buildImageEmbeddingsBatchWithRetry({
            candidates: [candidate],
            requestDelayMs: params.requestDelayMs,
            summary: params.summary,
          });

          const first = singleEmbedded[0];

          if (!first) {
            throw new Error("No embedding returned for single image");
          }

          rowsToInsert.push({
            product_id: params.productId,
            media_key: first.candidate.mediaKey,
            media_url: first.candidate.mediaUrl,
            file_name: first.candidate.fileName,
            embedding: vectorToLiteral(first.embedding),
          });
        } catch (imageErr) {
          params.summary.images_failed += 1;

          pushFailure(params.summary, {
            product_id: params.productId,
            media_key: candidate.mediaKey,
            media_url: candidate.mediaUrl,
            error: imageErr instanceof Error
              ? imageErr.message
              : String(imageErr),
          });
        }
      }
    }
  }

  return rowsToInsert;
}

async function rebuildEmbeddings(params: {
  productsTable: string;
  onlyAvailable: boolean;
  productId?: string;
  productIds?: string[];
  batchSize: number;
  replaceExisting: boolean;
  requestDelayMs: number;
}) {
  const products = await fetchProducts(params);

  const summary: RebuildSummary = {
    total_products_loaded: products.length,
    products_processed: 0,
    products_skipped_no_images: 0,
    images_found: 0,
    images_embedded: 0,
    images_failed: 0,
    jina_retries: 0,
    jina_rate_limit_retries: 0,
    failed_products: [],
  };

  for (const product of products) {
    const productId = cleanString(product.id);

    if (!productId) {
      pushFailure(summary, {
        product_id: null,
        error: "Product id is empty",
      });
      continue;
    }

    const candidates = collectMediaCandidates(product);

    if (candidates.length === 0) {
      summary.products_skipped_no_images += 1;
      continue;
    }

    summary.images_found += candidates.length;

    try {
      if (params.replaceExisting) {
        const { error: deleteError } = await supabase
          .from("product_image_embeddings")
          .delete()
          .eq("product_id", productId);

        if (deleteError) {
          throw new Error(
            `Delete old embeddings failed: ${deleteError.message}`,
          );
        }
      }

      const rowsToInsert = await embedCandidatesWithFallback({
        productId,
        candidates,
        summary,
        requestDelayMs: params.requestDelayMs,
      });

      if (rowsToInsert.length > 0) {
        const { error: insertError } = await supabase
          .from("product_image_embeddings")
          .insert(rowsToInsert);

        if (insertError) {
          throw new Error(`Insert embeddings failed: ${insertError.message}`);
        }

        summary.images_embedded += rowsToInsert.length;
      }

      summary.products_processed += 1;
    } catch (productErr) {
      pushFailure(summary, {
        product_id: productId,
        error: productErr instanceof Error
          ? productErr.message
          : String(productErr),
      });
    }
  }

  return summary;
}

Deno.serve(async (req: Request) => {
  try {
    if (req.method === "OPTIONS") {
      return new Response("ok", {
        status: 200,
        headers: corsHeaders,
      });
    }

    if (req.method !== "POST") {
      return json(
        {
          ok: false,
          error: "Method not allowed. Use POST.",
        },
        405,
      );
    }

    const body = (await req.json().catch(() => ({}))) as Record<
      string,
      unknown
    >;

    const productsTable = cleanString(body.products_table) ||
      DEFAULT_PRODUCTS_TABLE;

    const productId = cleanString(body.product_id) || undefined;

    const productIds = Array.isArray(body.product_ids)
      ? body.product_ids
        .map((item) => cleanString(item))
        .filter((item) => item.length > 0)
      : undefined;

    const onlyAvailable = body.only_available == null
      ? false
      : toBool(body.only_available);

    const replaceExisting = body.replace_existing == null
      ? true
      : toBool(body.replace_existing);

    const batchSize = clampInt(
      body.batch_size,
      DEFAULT_BATCH_SIZE,
      1,
      MAX_BATCH_SIZE,
    );

    const requestDelayMs = clampInt(
      body.request_delay_ms,
      DEFAULT_REQUEST_DELAY_MS,
      0,
      MAX_REQUEST_DELAY_MS,
    );

    const summary = await rebuildEmbeddings({
      productsTable,
      onlyAvailable,
      productId,
      productIds,
      batchSize,
      replaceExisting,
      requestDelayMs,
    });

    return json({
      ok: true,
      model: JINA_MODEL,
      dimensions: EMBEDDING_DIMENSIONS,
      products_table: productsTable,
      product_id: productId ?? null,
      product_ids_count: productIds?.length ?? 0,
      only_available: onlyAvailable,
      replace_existing: replaceExisting,
      batch_size: batchSize,
      jina_input_chunk_size: JINA_INPUT_CHUNK_SIZE,
      request_delay_ms: requestDelayMs,
      max_jina_retries: MAX_JINA_RETRIES,
      ...summary,
      failed_products_truncated:
        summary.failed_products.length >= MAX_FAILED_REPORTS,
    });
  } catch (err) {
    console.error("generate_product_image_embeddings error", {
      error: err instanceof Error ? err.message : String(err),
      stack: err instanceof Error ? err.stack : null,
    });

    return json(
      {
        ok: false,
        error: err instanceof Error ? err.message : String(err),
      },
      500,
    );
  }
});