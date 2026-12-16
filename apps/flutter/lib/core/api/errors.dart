// SPDX-License-Identifier: GPL-2.0-or-later

/// The error kinds of spec section 15, shared by every screen (each maps to one message key).
enum ApiErrorKind {
  network,
  unauthorized,
  forbidden,
  notFound,
  rateLimited,
  badInput,
  conflict,
  disabled,
  server,
  unknown,
}

class ApiError implements Exception {
  ApiError(this.kind, {this.message, this.status, this.code, this.requestId, this.retryAfter, this.field});

  final ApiErrorKind kind;
  final String? message;
  final int? status;
  final String? code;
  final String? requestId;
  final Duration? retryAfter;

  /// The field a `BAD_USER_INPUT` message names, when it can be found ("The field title is required.").
  final String? field;

  /// Maps an HTTP status and an optional problem/GraphQL code to a kind.
  static ApiErrorKind kindFor(int? status, String? code) {
    switch (code) {
      case 'UNAUTHENTICATED':
      case 'invalid_token':
      case 'expired_token':
        return ApiErrorKind.unauthorized;
      case 'FORBIDDEN':
      case 'forbidden':
      case 'insufficient_scope':
        return ApiErrorKind.forbidden;
      case 'NOT_FOUND':
      case 'not_found':
        return ApiErrorKind.notFound;
      case 'RATE_LIMITED':
        return ApiErrorKind.rateLimited;
      case 'BAD_USER_INPUT':
      case 'VALIDATION':
      case 'PARSE':
      case 'invalid':
        return ApiErrorKind.badInput;
      case 'CONFLICT':
        return ApiErrorKind.conflict;
      case 'DISABLED':
        return ApiErrorKind.disabled;
      case 'INTERNAL':
        return ApiErrorKind.server;
    }
    if (status == null) return ApiErrorKind.unknown;
    if (status == 401) return ApiErrorKind.unauthorized;
    if (status == 403) return ApiErrorKind.forbidden;
    if (status == 404) return ApiErrorKind.notFound;
    if (status == 409) return ApiErrorKind.conflict;
    if (status == 422 || status == 400) return ApiErrorKind.badInput;
    if (status == 429) return ApiErrorKind.rateLimited;
    if (status == 504) return ApiErrorKind.network;
    if (status >= 500) return ApiErrorKind.server;
    return ApiErrorKind.unknown;
  }

  static String? fieldFromMessage(String? message) {
    if (message == null) return null;
    final m = RegExp(r'field (?:"|“)?([a-z0-9_]+)(?:"|”)?', caseSensitive: false).firstMatch(message);
    return m?.group(1);
  }

  @override
  String toString() => 'ApiError($kind, $status, $code, $message)';
}
