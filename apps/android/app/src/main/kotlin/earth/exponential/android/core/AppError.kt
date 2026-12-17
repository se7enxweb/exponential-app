// SPDX-License-Identifier: GPL-2.0-or-later
package earth.exponential.android.core

import earth.exponential.client.ExponentialApiException
import java.io.IOException

/** Every failure the screens show, with the wording keys of spec 15. */
sealed class AppError(message: String) : Exception(message) {
    object Offline : AppError("offline")
    object Unauthorized : AppError("unauthorized")
    object Forbidden : AppError("forbidden")
    object NotFound : AppError("not found")
    data class RateLimited(val retryAfterSeconds: Long?) : AppError("rate limited")
    data class BadInput(val field: String?, val detail: String?) : AppError(detail ?: "bad input")
    data class Conflict(val detail: String?) : AppError(detail ?: "conflict")
    object Disabled : AppError("disabled")
    data class Server(val status: Int, val requestId: String?) : AppError("server $status")
    data class NotSupported(val what: String) : AppError("not supported: $what")
    data class Unknown(val detail: String?) : AppError(detail ?: "unknown")

    companion object {
        /** Maps an HTTP status and problem code to an error (spec 15). */
        fun fromStatus(status: Int, code: String?, requestId: String?, retryAfter: Long?, detail: String? = null, field: String? = null): AppError {
            when (code?.lowercase()) {
                "disabled" -> return Disabled
                "conflict" -> return Conflict(detail)
                "rate_limited" -> return RateLimited(retryAfter)
                "bad_user_input", "bad_request", "validation" -> return BadInput(field, detail)
                "forbidden" -> return Forbidden
                "not_found" -> return NotFound
                "invalid_token", "expired_token", "unauthenticated", "unauthorized" -> return Unauthorized
            }
            return when (status) {
                400, 422 -> BadInput(field, detail)
                401 -> Unauthorized
                403 -> Forbidden
                404 -> NotFound
                409, 412 -> Conflict(detail)
                429 -> RateLimited(retryAfter)
                in 500..599 -> Server(status, requestId)
                else -> Unknown(detail ?: "HTTP $status")
            }
        }

        /** Maps a GraphQL `extensions.code` (spec 15). */
        fun fromGraphQL(code: String?, message: String?, field: String?, requestId: String?): AppError = when (code?.uppercase()) {
            "FORBIDDEN" -> Forbidden
            "NOT_FOUND" -> NotFound
            "UNAUTHENTICATED", "UNAUTHORIZED" -> Unauthorized
            "BAD_USER_INPUT" -> BadInput(field, message)
            "CONFLICT" -> Conflict(message)
            "RATE_LIMITED" -> RateLimited(null)
            "DISABLED", "INTROSPECTION_DISABLED", "MUTATIONS_DISABLED" -> Disabled
            else -> Server(200, requestId)
        }

        fun from(t: Throwable): AppError = when (t) {
            is AppError -> t
            is ExponentialApiException -> fromStatus(t.statusCode, t.code, t.requestId, t.retryAfterSeconds, t.detail)
            is IOException -> Offline
            else -> Unknown(t.message)
        }
    }
}
