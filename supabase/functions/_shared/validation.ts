/**
 * Strict, dependency-free input validators for Edge Function request payloads.
 * All failures throw AppError(400/413/415) with consistent codes.
 */

import { AppError } from "./errors.ts";

const UUID_V4_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

// Disallow C0 control chars except optional CR/LF/TAB
const CONTROL_CHARS_STRICT = /[\u0000-\u001F\u007F]/;
const CONTROL_CHARS_ALLOW_NEWLINES = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/;

const FORBIDDEN_MAP_KEYS = new Set(["__proto__", "constructor", "prototype"]);

export type JsonRecord = Record<string, unknown>;

export async function parseJsonBody(
  req: Request,
  maxBytes = 65_536,
): Promise<JsonRecord> {
  const contentType = req.headers.get("content-type") ?? "";
  if (!contentType.toLowerCase().includes("application/json")) {
    throw new AppError(
      415,
      "UNSUPPORTED_MEDIA_TYPE",
      "Content-Type must be application/json.",
    );
  }

  const contentLengthHeader = req.headers.get("content-length");
  if (contentLengthHeader) {
    const contentLength = Number(contentLengthHeader);
    if (Number.isFinite(contentLength) && contentLength > maxBytes) {
      throw new AppError(
        413,
        "PAYLOAD_TOO_LARGE",
        `Request body exceeds maximum size of ${maxBytes} bytes.`,
      );
    }
  }

  const buffer = await req.arrayBuffer();
  if (buffer.byteLength === 0) {
    throw new AppError(400, "INVALID_JSON", "Request body must not be empty.");
  }
  if (buffer.byteLength > maxBytes) {
    throw new AppError(
      413,
      "PAYLOAD_TOO_LARGE",
      `Request body exceeds maximum size of ${maxBytes} bytes.`,
    );
  }

  let parsed: unknown;
  try {
    const text = new TextDecoder("utf-8", { fatal: true }).decode(buffer);
    parsed = JSON.parse(text);
  } catch {
    throw new AppError(400, "INVALID_JSON", "Request body must be valid UTF-8 JSON.");
  }

  if (parsed === null || typeof parsed !== "object" || Array.isArray(parsed)) {
    throw new AppError(
      400,
      "INVALID_INPUT",
      "Request body must be a JSON object.",
    );
  }

  return parsed as JsonRecord;
}

export function isUuidV4(value: unknown): value is string {
  return typeof value === "string" && UUID_V4_PATTERN.test(value);
}

export function assertUuidV4(value: unknown, field: string): string {
  if (typeof value !== "string" || !UUID_V4_PATTERN.test(value)) {
    throw new AppError(
      400,
      "INVALID_INPUT",
      `Field '${field}' must be a valid UUID v4.`,
    );
  }
  return value.toLowerCase();
}

export function assertOptionalUuidV4(
  value: unknown,
  field: string,
): string | undefined {
  if (value === undefined || value === null) return undefined;
  return assertUuidV4(value, field);
}

export interface StringValidationOptions {
  min?: number;
  max: number;
  trim?: boolean;
  allowNewlines?: boolean;
  pattern?: RegExp;
}

export function assertSafeString(
  value: unknown,
  field: string,
  opts: StringValidationOptions,
): string {
  if (typeof value !== "string") {
    throw new AppError(
      400,
      "INVALID_INPUT",
      `Field '${field}' must be a string.`,
    );
  }

  const normalized = opts.trim === false ? value : value.trim();
  const min = opts.min ?? 1;

  if (normalized.length < min || normalized.length > opts.max) {
    throw new AppError(
      400,
      "INVALID_INPUT",
      `Field '${field}' length must be between ${min} and ${opts.max} characters.`,
    );
  }

  const controlPattern = opts.allowNewlines
    ? CONTROL_CHARS_ALLOW_NEWLINES
    : CONTROL_CHARS_STRICT;
  if (controlPattern.test(normalized)) {
    throw new AppError(
      400,
      "INVALID_INPUT",
      `Field '${field}' contains disallowed control characters.`,
    );
  }

  if (opts.pattern && !opts.pattern.test(normalized)) {
    throw new AppError(
      400,
      "INVALID_INPUT",
      `Field '${field}' has an invalid format.`,
    );
  }

  return normalized;
}

export function assertOptionalSafeString(
  value: unknown,
  field: string,
  opts: StringValidationOptions,
): string | undefined {
  if (value === undefined || value === null) return undefined;
  return assertSafeString(value, field, opts);
}

export function assertEnum<const T extends readonly string[]>(
  value: unknown,
  field: string,
  allowed: T,
): T[number] {
  if (typeof value !== "string" || !allowed.includes(value)) {
    throw new AppError(
      400,
      "INVALID_INPUT",
      `Field '${field}' must be one of: ${allowed.join(", ")}.`,
    );
  }
  return value as T[number];
}

export function assertInt(
  value: unknown,
  field: string,
  opts: { min: number; max: number },
): number {
  if (typeof value !== "number" || !Number.isInteger(value)) {
    throw new AppError(
      400,
      "INVALID_INPUT",
      `Field '${field}' must be an integer.`,
    );
  }
  if (value < opts.min || value > opts.max) {
    throw new AppError(
      400,
      "INVALID_INPUT",
      `Field '${field}' must be between ${opts.min} and ${opts.max}.`,
    );
  }
  return value;
}

export function assertOptionalInt(
  value: unknown,
  field: string,
  opts: { min: number; max: number },
): number | undefined {
  if (value === undefined || value === null) return undefined;
  return assertInt(value, field, opts);
}

export function assertSafeUrl(
  value: unknown,
  field: string,
  allowedProtocols: readonly string[] = ["https:"],
): string {
  const raw = assertSafeString(value, field, { min: 8, max: 2048 });
  let parsed: URL;
  try {
    parsed = new URL(raw);
  } catch {
    throw new AppError(
      400,
      "INVALID_INPUT",
      `Field '${field}' must be a valid URL.`,
    );
  }
  if (!allowedProtocols.includes(parsed.protocol)) {
    throw new AppError(
      400,
      "INVALID_INPUT",
      `Field '${field}' uses a disallowed URL protocol.`,
    );
  }
  return parsed.toString();
}

/**
 * Validates an internal app route path (e.g., "/communities/123").
 * Rejects protocol-relative URLs ("//evil.com"), schemes, and backslashes.
 */
export function assertSafeRoute(value: unknown, field: string): string {
  const route = assertSafeString(value, field, { min: 1, max: 300 });
  if (
    !route.startsWith("/") ||
    route.startsWith("//") ||
    route.includes("\\") ||
    route.includes("://")
  ) {
    throw new AppError(
      400,
      "INVALID_INPUT",
      `Field '${field}' must be a safe relative route starting with '/'.`,
    );
  }
  return route;
}

/**
 * Validates a flat string->string metadata map (e.g. notification payload data).
 * Rejects prototype-pollution keys and caps entry count & sizes.
 */
export function assertSafeDataMap(
  value: unknown,
  field: string,
  opts: { maxEntries?: number; maxKeyLen?: number; maxValueLen?: number } = {},
): Record<string, string> {
  if (value === undefined || value === null) return {};
  if (typeof value !== "object" || Array.isArray(value)) {
    throw new AppError(
      400,
      "INVALID_INPUT",
      `Field '${field}' must be a JSON object of string values.`,
    );
  }

  const maxEntries = opts.maxEntries ?? 20;
  const maxKeyLen = opts.maxKeyLen ?? 64;
  const maxValueLen = opts.maxValueLen ?? 500;
  const entries = Object.entries(value as Record<string, unknown>);

  if (entries.length > maxEntries) {
    throw new AppError(
      400,
      "INVALID_INPUT",
      `Field '${field}' cannot contain more than ${maxEntries} keys.`,
    );
  }

  const safe: Record<string, string> = Object.create(null);
  for (const [k, v] of entries) {
    if (FORBIDDEN_MAP_KEYS.has(k)) {
      throw new AppError(
        400,
        "INVALID_INPUT",
        `Field '${field}' contains a disallowed key.`,
      );
    }
    if (!/^[A-Za-z0-9_.-]+$/.test(k) || k.length > maxKeyLen) {
      throw new AppError(
        400,
        "INVALID_INPUT",
        `Field '${field}' contains an invalid key name.`,
      );
    }
    if (typeof v !== "string" && typeof v !== "number" && typeof v !== "boolean") {
      throw new AppError(
        400,
        "INVALID_INPUT",
        `Field '${field}.${k}' must be a primitive string, number, or boolean.`,
      );
    }
    const strVal = String(v);
    if (strVal.length > maxValueLen || CONTROL_CHARS_STRICT.test(strVal)) {
      throw new AppError(
        400,
        "INVALID_INPUT",
        `Field '${field}.${k}' value is invalid or exceeds ${maxValueLen} characters.`,
      );
    }
    if (k === "route") {
      safe[k] = assertSafeRoute(strVal, `${field}.route`);
    } else {
      safe[k] = strVal;
    }
  }

  return { ...safe };
}
