import "@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

type JsonMap = Record<string, unknown>;

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-courier-secret, x-webhook-secret, x-courier-apply",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function jsonResponse(body: JsonMap, status = 200): Response {
  return new Response(JSON.stringify(body, null, 2), {
    status,
    headers: {
      ...corsHeaders,
      "Content-Type": "application/json; charset=utf-8",
    },
  });
}

function asText(value: unknown): string | null {
  if (value === null || value === undefined) return null;
  const text = String(value).trim();
  return text.length === 0 ? null : text;
}

function asNumber(value: unknown): number | null {
  if (value === null || value === undefined || value === "") return null;
  const numberValue = Number(value);
  return Number.isFinite(numberValue) ? numberValue : null;
}

function firstText(payload: JsonMap, keys: string[]): string | null {
  for (const key of keys) {
    const value = asText(payload[key]);
    if (value !== null) return value;
  }
  return null;
}

function firstNumber(payload: JsonMap, keys: string[]): number | null {
  for (const key of keys) {
    const value = asNumber(payload[key]);
    if (value !== null) return value;
  }
  return null;
}

function getRequestIp(req: Request): string | null {
  return (
    req.headers.get("cf-connecting-ip") ||
    req.headers.get("x-forwarded-for") ||
    req.headers.get("x-real-ip")
  );
}

function isTruthy(value: string | null | undefined): boolean {
  if (!value) return false;
  const text = value.trim().toLowerCase();
  return text === "true" || text === "1" || text === "yes" || text === "on";
}

function isSecretValid(req: Request): boolean {
  const expectedSecret = Deno.env.get("COURIER_WEBHOOK_SECRET")?.trim();

  // السر إجباري حتى لا ينفتح الويب هوك للعامة بالغلط.
  if (!expectedSecret) return false;

  const receivedSecret =
    req.headers.get("x-courier-secret") ||
    req.headers.get("x-webhook-secret") ||
    "";

  return receivedSecret.trim() === expectedSecret;
}

function getApplyInfo(req: Request): {
  applyStatus: boolean;
  applyAllowedByServer: boolean;
  applyRequestedByHeader: boolean;
} {
  // حماية مزدوجة:
  // 1) لازم السيرفر يسمح من خلال COURIER_WEBHOOK_ALLOW_APPLY=true.
  // 2) ولازم الطلب نفسه يرسل header: x-courier-apply=true.
  // إذا واحد منهن ناقص، يبقى Safe Mode وما يغيّر customer_orders.
  const applyAllowedByServer = isTruthy(
    Deno.env.get("COURIER_WEBHOOK_ALLOW_APPLY"),
  );

  const applyRequestedByHeader = isTruthy(
    req.headers.get("x-courier-apply"),
  );

  return {
    applyStatus: applyAllowedByServer && applyRequestedByHeader,
    applyAllowedByServer,
    applyRequestedByHeader,
  };
}

function buildRawPayload(
  payload: JsonMap,
  req: Request,
  applyInfo: JsonMap,
): JsonMap {
  return {
    ...payload,
    _received_by: "courier_status_webhook",
    _received_at: new Date().toISOString(),
    _method: req.method,
    _safe_apply_info: applyInfo,
  };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return jsonResponse(
      {
        ok: false,
        error: "METHOD_NOT_ALLOWED",
        message: "Only POST is allowed.",
      },
      405,
    );
  }

  if (!isSecretValid(req)) {
    return jsonResponse(
      {
        ok: false,
        error: "UNAUTHORIZED",
        message: "Invalid or missing courier webhook secret.",
      },
      401,
    );
  }

  let payload: JsonMap;

  try {
    payload = await req.json();
  } catch (_error) {
    return jsonResponse(
      {
        ok: false,
        error: "INVALID_JSON",
        message: "Request body must be valid JSON.",
      },
      400,
    );
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey =
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ||
    Deno.env.get("SERVICE_ROLE_KEY");

  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse(
      {
        ok: false,
        error: "SERVER_CONFIG_ERROR",
        message:
          "Missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY in Edge Function secrets.",
      },
      500,
    );
  }

  const supabase = createClient(supabaseUrl, serviceRoleKey, {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
    },
  });

  const orderId = firstText(payload, [
    "order_id",
    "orderId",
    "senderSystemCaseId",
    "custReceiptNoOri",
    "internal_order_id",
    "internalOrderId",
  ]);

  const trackingNumber = firstText(payload, [
    "courier_tracking_number",
    "tracking_number",
    "trackingNumber",
    "caseid",
    "caseId",
    "case_id",
    "shipment_id",
    "shipmentId",
    "barcode",
  ]);

  const courierCompanyName =
    firstText(payload, [
      "courier_company_name",
      "courierCompanyName",
      "company",
      "company_name",
      "courier",
      "delivery_company",
      "deliveryCompany",
    ]) || "External Courier";

  const externalStatus = firstText(payload, [
    "external_status",
    "externalStatus",
    "status",
    "shipmentStatus",
    "shipment_status",
    "delivery_status",
    "deliveryStatus",
    "state",
  ]);

  const externalEventId = firstText(payload, [
    "external_event_id",
    "externalEventId",
    "event_id",
    "eventId",
    "webhook_id",
    "webhookId",
  ]);

  const courierNote = firstText(payload, [
    "courier_note",
    "courierNote",
    "note",
    "notes",
    "remark",
    "rmk",
    "message",
  ]);

  const receiptAmountIqd = firstNumber(payload, [
    "receipt_amount_iqd",
    "receiptAmtIqd",
    "receipt_amount",
    "receiptAmount",
    "total_final",
    "final_total",
  ]);

  const courierActualFee = firstNumber(payload, [
    "courier_actual_fee",
    "shipmentCharge",
    "shipment_charge",
    "delivery_fee",
    "deliveryFee",
  ]);

  const collectedAmountIqd = firstNumber(payload, [
    "collected_amount_iqd",
    "collectedAmountIqd",
    "collected_amount",
    "collectedAmount",
  ]);

  const externalStatusAtText = firstText(payload, [
    "external_status_at",
    "externalStatusAt",
    "status_at",
    "statusAt",
    "updated_at",
    "updatedAt",
  ]);

  const externalStatusAt =
    externalStatusAtText && !Number.isNaN(Date.parse(externalStatusAtText))
      ? externalStatusAtText
      : null;

  if (!orderId && !trackingNumber) {
    return jsonResponse(
      {
        ok: false,
        error: "MISSING_ORDER_REFERENCE",
        message:
          "Send at least one of: order_id, senderSystemCaseId, custReceiptNoOri, courier_tracking_number, caseid, tracking_number.",
      },
      400,
    );
  }

  if (!externalStatus) {
    return jsonResponse(
      {
        ok: false,
        error: "MISSING_STATUS",
        message:
          "Send status using one of: status, external_status, shipmentStatus, delivery_status.",
      },
      400,
    );
  }

  const applyInfo = getApplyInfo(req);
  const requestId = req.headers.get("x-request-id") || crypto.randomUUID();

  const { data, error } = await supabase.rpc(
    "rizq_receive_courier_status_event",
    {
      p_order_id: orderId,
      p_courier_tracking_number: trackingNumber,
      p_courier_company_name: courierCompanyName,
      p_external_status: externalStatus,
      p_external_event_id: externalEventId,
      p_event_source: "courier_webhook",
      p_raw_payload: buildRawPayload(payload, req, {
        apply_status: applyInfo.applyStatus,
        apply_allowed_by_server: applyInfo.applyAllowedByServer,
        apply_requested_by_header: applyInfo.applyRequestedByHeader,
      }),
      p_receipt_amount_iqd: receiptAmountIqd,
      p_courier_actual_fee: courierActualFee,
      p_collected_amount_iqd: collectedAmountIqd,
      p_courier_note: courierNote,
      p_external_status_at: externalStatusAt,
      p_apply: applyInfo.applyStatus,
      p_request_id: requestId,
      p_request_ip: getRequestIp(req),
      p_request_user_agent: req.headers.get("user-agent"),
    },
  );

  if (error) {
    return jsonResponse(
      {
        ok: false,
        error: "RPC_ERROR",
        message: error.message,
        details: error,
      },
      500,
    );
  }

  const safeMode = !applyInfo.applyStatus;

  return jsonResponse(
    {
      ok: true,
      webhook: "courier_status_webhook",
      safe_mode: safeMode,
      apply_status: applyInfo.applyStatus,
      apply_allowed_by_server: applyInfo.applyAllowedByServer,
      apply_requested_by_header: applyInfo.applyRequestedByHeader,
      message: applyInfo.applyStatus
        ? "Courier status event received and applied to customer_orders."
        : "Courier status event received and logged only. customer_orders was not updated because safe mode is enabled.",
      result: data,
    },
    200,
  );
});