// SPDX-License-Identifier: GPL-2.0-or-later
// One error model for REST, GraphQL and OAuth answers (spec section 15): every screen maps an error to a kind and a
// message key, never to raw server text alone.
import { ExponentialApiError } from '@exponentialcms/client-typescript';

export type ErrorKind =
  | 'network'
  | 'unauthorized'
  | 'forbidden'
  | 'not_found'
  | 'rate_limited'
  | 'bad_input'
  | 'conflict'
  | 'disabled'
  | 'server'
  | 'unknown';

export class AppError extends Error {
  readonly kind: ErrorKind;
  readonly status: number | null;
  readonly requestId: string | null;
  readonly retryAfter: number | null;
  readonly field: string | null;
  readonly detail: string | null;
  constructor(kind: ErrorKind, init: { status?: number | null; requestId?: string | null; retryAfter?: number | null; field?: string | null; detail?: string | null; cause?: unknown } = {}) {
    super(init.detail ?? kind, { cause: init.cause });
    this.name = 'AppError';
    this.kind = kind;
    this.status = init.status ?? null;
    this.requestId = init.requestId ?? null;
    this.retryAfter = init.retryAfter ?? null;
    this.field = init.field ?? null;
    this.detail = init.detail ?? null;
  }
}

const CODE_KIND: Record<string, ErrorKind> = {
  unauthorized: 'unauthorized',
  UNAUTHENTICATED: 'unauthorized',
  invalid_token: 'unauthorized',
  expired_token: 'unauthorized',
  forbidden: 'forbidden',
  FORBIDDEN: 'forbidden',
  not_found: 'not_found',
  NOT_FOUND: 'not_found',
  rate_limited: 'rate_limited',
  RATE_LIMITED: 'rate_limited',
  bad_request: 'bad_input',
  BAD_USER_INPUT: 'bad_input',
  invalid_request: 'bad_input',
  CONFLICT: 'conflict',
  conflict: 'conflict',
  disabled: 'disabled',
  DISABLED: 'disabled',
  internal: 'server',
  INTERNAL: 'server',
  INTERNAL_SERVER_ERROR: 'server',
};

export function kindFromStatus(status: number): ErrorKind {
  if (status === 401) return 'unauthorized';
  if (status === 403) return 'forbidden';
  if (status === 404) return 'not_found';
  if (status === 409) return 'conflict';
  if (status === 429) return 'rate_limited';
  if (status === 400 || status === 422) return 'bad_input';
  if (status >= 500) return 'server';
  return 'unknown';
}

export function kindFromCode(code: string | null | undefined, status?: number): ErrorKind {
  if (code && CODE_KIND[code]) return CODE_KIND[code]!;
  return status ? kindFromStatus(status) : 'unknown';
}

/** Any thrown value as an AppError. */
export function toAppError(error: unknown): AppError {
  if (error instanceof AppError) return error;
  if (error instanceof ExponentialApiError) {
    return new AppError(kindFromCode(error.problem?.code, error.status), {
      status: error.status,
      requestId: error.problem?.requestId ?? null,
      detail: error.problem?.detail ?? null,
      cause: error,
    });
  }
  if (error instanceof DOMException && error.name === 'AbortError') return new AppError('network', { detail: 'aborted', cause: error });
  if (error instanceof TypeError) return new AppError('network', { cause: error });
  return new AppError('unknown', { cause: error, detail: error instanceof Error ? error.message : null });
}

/** The catalog key of the message an error shows (spec section 15 wording keys). */
export function errorMessageKey(kind: ErrorKind): string {
  return `error_${kind}_message`;
}
