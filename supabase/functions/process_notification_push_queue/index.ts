import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.48.1';

type ServiceAccount = {
  project_id: string;
  client_email: string;
  private_key: string;
};

type QueueRow = {
  id: string;
  notification_id: string | null;
  user_id: string | null;
  title: string;
  body: string;
  payload: Record<string, unknown> | null;
};

type TokenRow = {
  id: string;
  fcm_token: string;
};

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type, x-push-secret',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

const RIZQ_ANDROID_CHANNEL_ID = 'rizq_notifications';

const SILENT_ORDER_STATUSES = new Set([
  'reviewing',
  'preparing',
  'ready_for_courier',
  'delivering',
]);

let cachedAccessToken = '';
let cachedAccessTokenExpiresAt = 0;
let cachedServiceAccount: ServiceAccount | null = null;

function jsonResponse(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      'Content-Type': 'application/json; charset=utf-8',
    },
  });
}

function decodeBase64Utf8(value: string): string {
  const binary = atob(value);
  const bytes = new Uint8Array(binary.length);

  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }

  return new TextDecoder().decode(bytes);
}

function getServiceAccount(): ServiceAccount {
  if (cachedServiceAccount != null) return cachedServiceAccount;

  const serviceAccountB64 = Deno.env.get('FIREBASE_SERVICE_ACCOUNT_B64') ?? '';
  const serviceAccountJson = Deno.env.get('FIREBASE_SERVICE_ACCOUNT_JSON') ?? '';

  const raw = serviceAccountB64.trim().length > 0
    ? decodeBase64Utf8(serviceAccountB64.trim())
    : serviceAccountJson.trim();

  if (raw.trim().length === 0) {
    throw new Error('Missing FIREBASE_SERVICE_ACCOUNT_B64 secret');
  }

  const parsed = JSON.parse(raw) as ServiceAccount;

  if (!parsed.project_id || !parsed.client_email || !parsed.private_key) {
    throw new Error('Invalid Firebase service account secret');
  }

  cachedServiceAccount = parsed;
  return parsed;
}

function base64UrlFromString(value: string): string {
  const bytes = new TextEncoder().encode(value);
  let binary = '';

  for (const byte of bytes) {
    binary += String.fromCharCode(byte);
  }

  return btoa(binary)
    .replaceAll('+', '-')
    .replaceAll('/', '_')
    .replaceAll('=', '');
}

function base64UrlFromBuffer(buffer: ArrayBuffer): string {
  const bytes = new Uint8Array(buffer);
  let binary = '';

  for (const byte of bytes) {
    binary += String.fromCharCode(byte);
  }

  return btoa(binary)
    .replaceAll('+', '-')
    .replaceAll('/', '_')
    .replaceAll('=', '');
}

function pemToArrayBuffer(pem: string): ArrayBuffer {
  const b64 = pem
    .replace('-----BEGIN PRIVATE KEY-----', '')
    .replace('-----END PRIVATE KEY-----', '')
    .replace(/\s/g, '');

  const binary = atob(b64);
  const bytes = new Uint8Array(binary.length);

  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }

  return bytes.buffer;
}

async function createJwt(serviceAccount: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);

  const header = {
    alg: 'RS256',
    typ: 'JWT',
  };

  const claim = {
    iss: serviceAccount.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  };

  const unsignedJwt = `${base64UrlFromString(JSON.stringify(header))}.${base64UrlFromString(JSON.stringify(claim))}`;

  const privateKey = await crypto.subtle.importKey(
    'pkcs8',
    pemToArrayBuffer(serviceAccount.private_key),
    {
      name: 'RSASSA-PKCS1-v1_5',
      hash: 'SHA-256',
    },
    false,
    ['sign'],
  );

  const signature = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    privateKey,
    new TextEncoder().encode(unsignedJwt),
  );

  return `${unsignedJwt}.${base64UrlFromBuffer(signature)}`;
}

async function getFirebaseAccessToken(): Promise<string> {
  const now = Date.now();

  if (cachedAccessToken && now < cachedAccessTokenExpiresAt - 60_000) {
    return cachedAccessToken;
  }

  const serviceAccount = getServiceAccount();
  const assertion = await createJwt(serviceAccount);

  const response = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/x-www-form-urlencoded',
    },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });

  const data = await response.json();

  if (!response.ok) {
    throw new Error(`Firebase OAuth failed: ${JSON.stringify(data)}`);
  }

  cachedAccessToken = String(data.access_token ?? '');
  cachedAccessTokenExpiresAt = now + Number(data.expires_in ?? 3600) * 1000;

  if (!cachedAccessToken) {
    throw new Error('Firebase OAuth returned empty access token');
  }

  return cachedAccessToken;
}

function normalizeText(value: unknown): string {
  return String(value ?? '').trim().toLowerCase();
}

function getPayloadString(payload: Record<string, unknown>, key: string): string {
  return String(payload[key] ?? '').trim();
}

function isSilentOrderNotification(row: QueueRow): boolean {
  const payload = row.payload ?? {};

  const type = normalizeText(payload.type);
  const orderStatus = normalizeText(payload.order_status);
  const orderId = getPayloadString(payload, 'order_id');

  if (type === 'order_created') {
    return true;
  }

  if (type === 'order_status' && SILENT_ORDER_STATUSES.has(orderStatus)) {
    return true;
  }

  if (orderId.length > 0 && SILENT_ORDER_STATUSES.has(orderStatus)) {
    return true;
  }

  return false;
}

function stringifyDataPayload(payload: Record<string, unknown>): Record<string, string> {
  const result: Record<string, string> = {};

  for (const [key, value] of Object.entries(payload)) {
    if (value === null || value === undefined) continue;

    if (typeof value === 'string') {
      result[key] = value;
    } else if (typeof value === 'number' || typeof value === 'boolean') {
      result[key] = String(value);
    } else {
      result[key] = JSON.stringify(value);
    }
  }

  return result;
}

function safeJsonParse(value: string): Record<string, unknown> | null {
  try {
    const parsed = JSON.parse(value);

    if (parsed != null && typeof parsed === 'object' && !Array.isArray(parsed)) {
      return parsed as Record<string, unknown>;
    }

    return null;
  } catch (_) {
    return null;
  }
}

function collectFcmErrorText(status: number, responseText: string): string {
  const parsed = safeJsonParse(responseText);

  if (!parsed) {
    return `FCM ${status}: ${responseText}`;
  }

  const error = parsed.error;

  if (error != null && typeof error === 'object' && !Array.isArray(error)) {
    const errorObj = error as Record<string, unknown>;
    const message = String(errorObj.message ?? '');
    const fcmStatus = String(errorObj.status ?? '');
    const details = JSON.stringify(errorObj.details ?? []);

    return `FCM ${status}: ${fcmStatus} ${message} ${details}`.trim();
  }

  return `FCM ${status}: ${responseText}`;
}

function isInvalidFcmTokenError(status: number, responseText: string): boolean {
  const text = responseText.toLowerCase();

  if (status === 404) return true;

  if (text.includes('unregistered')) return true;
  if (text.includes('registration-token-not-registered')) return true;
  if (text.includes('sender_id_mismatch')) return true;
  if (text.includes('invalid registration token')) return true;

  const parsed = safeJsonParse(responseText);
  const error = parsed?.error;

  if (error != null && typeof error === 'object' && !Array.isArray(error)) {
    const errorObj = error as Record<string, unknown>;
    const details = errorObj.details;

    if (Array.isArray(details)) {
      for (const item of details) {
        if (item != null && typeof item === 'object' && !Array.isArray(item)) {
          const detail = item as Record<string, unknown>;
          const errorCode = normalizeText(detail.errorCode);

          if (errorCode === 'unregistered' || errorCode === 'sender_id_mismatch') {
            return true;
          }
        }
      }
    }
  }

  return false;
}

function buildFcmPayload(params: {
  token: string;
  title: string;
  body: string;
  payload: Record<string, unknown>;
}): Record<string, unknown> {
  const dataPayload = stringifyDataPayload({
    ...params.payload,
    click_action: 'FLUTTER_NOTIFICATION_CLICK',
  });

  return {
    message: {
      token: params.token,
      notification: {
        title: params.title,
        body: params.body,
      },
      data: dataPayload,
      android: {
        priority: 'HIGH',
        notification: {
          sound: 'default',
          channel_id: RIZQ_ANDROID_CHANNEL_ID,
        },
      },
      apns: {
        headers: {
          'apns-priority': '10',
        },
        payload: {
          aps: {
            sound: 'default',
          },
        },
      },
    },
  };
}

async function sendFcmToToken(params: {
  token: string;
  title: string;
  body: string;
  payload: Record<string, unknown>;
}): Promise<{ ok: boolean; invalidToken: boolean; error?: string }> {
  const serviceAccount = getServiceAccount();
  const accessToken = await getFirebaseAccessToken();

  const response = await fetch(
    `https://fcm.googleapis.com/v1/projects/${serviceAccount.project_id}/messages:send`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json; charset=utf-8',
      },
      body: JSON.stringify(buildFcmPayload(params)),
    },
  );

  const text = await response.text();

  if (response.ok) {
    return { ok: true, invalidToken: false };
  }

  return {
    ok: false,
    invalidToken: isInvalidFcmTokenError(response.status, text),
    error: collectFcmErrorText(response.status, text),
  };
}

async function markQueueRowAsProcessing(
  admin: ReturnType<typeof createClient>,
  row: QueueRow,
): Promise<boolean> {
  const now = new Date().toISOString();

  const { data, error } = await admin
    .from('notification_push_queue')
    .update({
      status: 'processing',
      error_message: `Processing started at ${now}`,
      sent_at: now,
    })
    .eq('id', row.id)
    .eq('status', 'pending')
    .select('id')
    .limit(1);

  if (error) throw error;

  return Array.isArray(data) && data.length > 0;
}

async function recoverStuckProcessingRows(
  admin: ReturnType<typeof createClient>,
): Promise<number> {
  const cutoff = new Date(Date.now() - 15 * 60 * 1000).toISOString();

  const { data, error } = await admin
    .from('notification_push_queue')
    .update({
      status: 'pending',
      error_message: 'Recovered from stuck processing state',
      sent_at: null,
    })
    .eq('status', 'processing')
    .lt('sent_at', cutoff)
    .select('id');

  if (error) throw error;

  return Array.isArray(data) ? data.length : 0;
}

function dedupeTokens(tokens: TokenRow[]): Array<{ id: string; token: string }> {
  const byToken = new Map<string, { id: string; token: string }>();

  for (const item of tokens) {
    const token = String(item.fcm_token ?? '').trim();

    if (token.length === 0) continue;
    if (byToken.has(token)) continue;

    byToken.set(token, {
      id: item.id,
      token,
    });
  }

  return Array.from(byToken.values());
}

async function markQueueRowAsSkipped(
  admin: ReturnType<typeof createClient>,
  row: QueueRow,
  message: string,
): Promise<void> {
  await admin
    .from('notification_push_queue')
    .update({
      status: 'skipped',
      error_message: message,
      sent_at: null,
    })
    .eq('id', row.id);
}

async function markQueueRowAsFailed(
  admin: ReturnType<typeof createClient>,
  row: QueueRow,
  message: string,
): Promise<void> {
  await admin
    .from('notification_push_queue')
    .update({
      status: 'failed',
      error_message: message,
      sent_at: null,
    })
    .eq('id', row.id);
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  if (req.method !== 'POST') {
    return jsonResponse({ ok: false, error: 'POST only' }, 405);
  }

  try {
    const pushSecret = Deno.env.get('PUSH_QUEUE_SECRET') ?? '';
    const providedSecret = req.headers.get('x-push-secret') ?? '';

    if (!pushSecret || providedSecret !== pushSecret) {
      return jsonResponse({ ok: false, error: 'Unauthorized push processor call' }, 401);
    }

    const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
    const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';

    if (!supabaseUrl || !serviceRoleKey) {
      throw new Error('Missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY');
    }

    const body = await req.json().catch(() => ({}));
    const limit = Math.min(Math.max(Number(body.limit ?? 20), 1), 100);

    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: {
        persistSession: false,
        autoRefreshToken: false,
      },
    });

    const recovered_processing = await recoverStuckProcessingRows(admin);

    const { data: queueRows, error: queueError } = await admin
      .from('notification_push_queue')
      .select('id, notification_id, user_id, title, body, payload')
      .eq('status', 'pending')
      .order('created_at', { ascending: true })
      .limit(limit);

    if (queueError) throw queueError;

    const rows = (queueRows ?? []) as QueueRow[];

    let sent = 0;
    let failed = 0;
    let noToken = 0;
    let invalidTokens = 0;
    let skippedSilent = 0;
    let skippedAlreadyPicked = 0;

    const errors: string[] = [];

    for (const row of rows) {
      const locked = await markQueueRowAsProcessing(admin, row);

      if (!locked) {
        skippedAlreadyPicked++;
        continue;
      }

      try {
        if (isSilentOrderNotification(row)) {
          skippedSilent++;
          await markQueueRowAsSkipped(
            admin,
            row,
            'Skipped: silent order notification policy',
          );
          continue;
        }

        const queueUserId = String(row.user_id ?? '').trim();

        if (!queueUserId) {
          failed++;
          await markQueueRowAsFailed(admin, row, 'Queue row has no user_id');
          continue;
        }

        const { data: tokenRows, error: tokenError } = await admin
          .from('user_fcm_tokens')
          .select('id, fcm_token')
          .eq('is_active', true)
          .or(`user_id.eq.${queueUserId},account_user_id.eq.${queueUserId}`);

        if (tokenError) {
          failed++;
          const message = `Token query failed: ${tokenError.message}`;
          errors.push(message);
          await markQueueRowAsFailed(admin, row, message);
          continue;
        }

        const tokens = dedupeTokens((tokenRows ?? []) as TokenRow[]);

        if (tokens.length === 0) {
          noToken++;
          await admin
            .from('notification_push_queue')
            .update({
              status: 'no_token',
              error_message: 'No active FCM token for this user_id',
              sent_at: null,
            })
            .eq('id', row.id);
          continue;
        }

        let successForRow = 0;
        const rowErrors: string[] = [];

        for (const token of tokens) {
          const result = await sendFcmToToken({
            token: token.token,
            title: row.title,
            body: row.body,
            payload: {
              ...(row.payload ?? {}),
              queue_id: row.id,
              notification_id: row.notification_id ?? '',
              channel_id: RIZQ_ANDROID_CHANNEL_ID,
            },
          });

          if (result.ok) {
            successForRow++;
            continue;
          }

          rowErrors.push(result.error ?? 'Unknown FCM error');

          if (result.invalidToken) {
            invalidTokens++;

            await admin
              .from('user_fcm_tokens')
              .update({
                is_active: false,
                updated_at: new Date().toISOString(),
              })
              .eq('id', token.id);
          }
        }

        if (successForRow > 0) {
          sent++;

          await admin
            .from('notification_push_queue')
            .update({
              status: 'sent',
              sent_at: new Date().toISOString(),
              error_message: rowErrors.length > 0
                ? rowErrors.slice(0, 2).join(' | ')
                : null,
            })
            .eq('id', row.id);
        } else {
          failed++;

          const message = rowErrors.slice(0, 3).join(' | ') || 'All FCM sends failed';
          errors.push(message);

          await markQueueRowAsFailed(admin, row, message);
        }
      } catch (rowError) {
        failed++;

        const message = rowError instanceof Error ? rowError.message : String(rowError);
        errors.push(message);

        await markQueueRowAsFailed(admin, row, message);
      }
    }

    return jsonResponse({
      ok: true,
      picked: rows.length,
      sent,
      failed,
      no_token: noToken,
      invalid_tokens: invalidTokens,
      skipped_silent: skippedSilent,
      skipped_already_picked: skippedAlreadyPicked,
      recovered_processing,
      android_channel_id: RIZQ_ANDROID_CHANNEL_ID,
      errors: errors.slice(0, 5),
    });
  } catch (e) {
    return jsonResponse({
      ok: false,
      error: e instanceof Error ? e.message : String(e),
    }, 500);
  }
});