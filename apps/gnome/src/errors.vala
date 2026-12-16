// SPDX-License-Identifier: GPL-2.0-or-later
// Error mapping (docs/spec.md, section 15): every HTTP status, problem code and GraphQL error code becomes one kind
// with one wording, the same on every platform.

namespace Exp {

    public errordomain AppError {
        NETWORK,
        UNAUTHORIZED,
        FORBIDDEN,
        NOT_FOUND,
        RATE_LIMITED,
        BAD_INPUT,
        CONFLICT,
        DISABLED,
        SERVER,
        NOT_EXPONENTIAL,
        TOO_OLD,
        UNKNOWN
    }

    /** The kinds of failure, in the order of the codes of AppError. */
    public enum FailureKind {
        NETWORK, UNAUTHORIZED, FORBIDDEN, NOT_FOUND, RATE_LIMITED, BAD_INPUT, CONFLICT, DISABLED, SERVER,
        NOT_EXPONENTIAL, TOO_OLD, UNKNOWN
    }

    public class Failure : Object {
        public FailureKind kind = FailureKind.UNKNOWN;
        public uint status = 0;
        public string? code = null;
        public string? detail = null;
        public string? request_id = null;
        public int retry_after = 0;
        /** The field a BAD_USER_INPUT message names, when it names one. */
        public string? field = null;

        /** From an HTTP answer: status, the RFC 9457 problem body (may be empty) and headers. */
        public static Failure from_http (uint status, string? body, string? request_id, string? retry_after) {
            var f = new Failure ();
            f.status = status;
            f.request_id = request_id;
            if (retry_after != null) f.retry_after = int.parse (retry_after);
            if (body != null && body.strip ().has_prefix ("{")) {
                try {
                    var p = new Json.Parser ();
                    p.load_from_data (body);
                    var o = p.get_root ().get_object ();
                    if (o.has_member ("code") && o.get_member ("code").get_value_type () == typeof (string)) f.code = o.get_string_member ("code");
                    else if (o.has_member ("error") && o.get_member ("error").get_value_type () == typeof (string)) f.code = o.get_string_member ("error");
                    if (o.has_member ("detail") && o.get_member ("detail").get_value_type () == typeof (string)) f.detail = o.get_string_member ("detail");
                    else if (o.has_member ("title") && o.get_member ("title").get_value_type () == typeof (string)) f.detail = o.get_string_member ("title");
                    if (f.request_id == null && o.has_member ("requestId") && o.get_member ("requestId").get_value_type () == typeof (string))
                        f.request_id = o.get_string_member ("requestId");
                } catch (Error e) {
                }
            }
            var c = (f.code ?? "").up ();
            if (status == 0) f.kind = FailureKind.NETWORK;
            else if (c == "DISABLED") f.kind = FailureKind.DISABLED;
            else if (status == 401) f.kind = FailureKind.UNAUTHORIZED;
            else if (status == 403) f.kind = FailureKind.FORBIDDEN;
            else if (status == 404) f.kind = FailureKind.NOT_FOUND;
            else if (status == 409 || c == "CONFLICT") f.kind = FailureKind.CONFLICT;
            else if (status == 429) f.kind = FailureKind.RATE_LIMITED;
            else if (status == 400 || status == 422) f.kind = FailureKind.BAD_INPUT;
            else if (status >= 500) f.kind = FailureKind.SERVER;
            return f;
        }

        /** From the errors array of a GraphQL answer (extensions.code). */
        public static Failure from_graphql (Json.Array errors, string? request_id) {
            var f = new Failure ();
            f.status = 200;
            f.request_id = request_id;
            if (errors.get_length () == 0) return f;
            var e = errors.get_object_element (0);
            if (e.has_member ("message")) f.detail = e.get_string_member ("message");
            if (e.has_member ("extensions") && e.get_member ("extensions").get_node_type () == Json.NodeType.OBJECT) {
                var x = e.get_object_member ("extensions");
                if (x.has_member ("code")) f.code = x.get_string_member ("code");
                if (x.has_member ("field") && x.get_member ("field").get_value_type () == typeof (string)) f.field = x.get_string_member ("field");
                if (x.has_member ("requestId") && f.request_id == null) f.request_id = x.get_string_member ("requestId");
            }
            switch ((f.code ?? "").up ()) {
            case "UNAUTHENTICATED": f.kind = FailureKind.UNAUTHORIZED; break;
            case "FORBIDDEN": f.kind = FailureKind.FORBIDDEN; break;
            case "NOT_FOUND": f.kind = FailureKind.NOT_FOUND; break;
            case "RATE_LIMITED": f.kind = FailureKind.RATE_LIMITED; break;
            case "BAD_USER_INPUT": f.kind = FailureKind.BAD_INPUT; break;
            case "CONFLICT": f.kind = FailureKind.CONFLICT; break;
            case "DISABLED": f.kind = FailureKind.DISABLED; break;
            case "INTERNAL": case "INTERNAL_SERVER_ERROR": f.kind = FailureKind.SERVER; break;
            default: f.kind = FailureKind.UNKNOWN; break;
            }
            if (f.field == null && f.kind == FailureKind.BAD_INPUT && f.detail != null) {
                // "Field \"title\": ..." names the field in the message when extensions do not
                MatchInfo mi;
                if (/[Ff]ield "?([a-z0-9_]+)"?/.match (f.detail, 0, out mi)) f.field = mi.fetch (1);
            }
            return f;
        }

        /** The wording of the spec, translated. */
        public string user_message () {
            switch (kind) {
            case FailureKind.NETWORK: return _("The site cannot be reached. Check your connection and try again.");
            case FailureKind.UNAUTHORIZED: return _("Your sign-in has expired. Please sign in again.");
            case FailureKind.FORBIDDEN: return _("You don’t have permission to do this.");
            case FailureKind.NOT_FOUND: return _("Not found or not visible to you.");
            case FailureKind.RATE_LIMITED:
                return retry_after > 0
                    ? ngettext ("Too many requests. Try again in %d second.", "Too many requests. Try again in %d seconds.", retry_after).printf (retry_after)
                    : _("Too many requests. Try again in a moment.");
            case FailureKind.BAD_INPUT: return detail ?? _("The site did not accept the input.");
            case FailureKind.CONFLICT: return _("Someone published a newer version.");
            case FailureKind.DISABLED: return _("This feature is switched off on this site.");
            case FailureKind.SERVER:
                return request_id != null
                    ? _("The site had a problem (request %s).").printf (request_id)
                    : _("The site had a problem.");
            case FailureKind.NOT_EXPONENTIAL: return _("This address is not an Exponential site.");
            case FailureKind.TOO_OLD: return _("This site runs a version of Exponential that is too old for the app (6.0.15 or later is needed).");
            default: return detail ?? _("Something went wrong.");
            }
        }

        public Error to_error () {
            var m = user_message ();
            switch (kind) {
            case FailureKind.NETWORK: return new AppError.NETWORK ("%s", m);
            case FailureKind.UNAUTHORIZED: return new AppError.UNAUTHORIZED ("%s", m);
            case FailureKind.FORBIDDEN: return new AppError.FORBIDDEN ("%s", m);
            case FailureKind.NOT_FOUND: return new AppError.NOT_FOUND ("%s", m);
            case FailureKind.RATE_LIMITED: return new AppError.RATE_LIMITED ("%s", m);
            case FailureKind.BAD_INPUT: return new AppError.BAD_INPUT ("%s", m);
            case FailureKind.CONFLICT: return new AppError.CONFLICT ("%s", m);
            case FailureKind.DISABLED: return new AppError.DISABLED ("%s", m);
            case FailureKind.SERVER: return new AppError.SERVER ("%s", m);
            case FailureKind.NOT_EXPONENTIAL: return new AppError.NOT_EXPONENTIAL ("%s", m);
            case FailureKind.TOO_OLD: return new AppError.TOO_OLD ("%s", m);
            default: return new AppError.UNKNOWN ("%s", m);
            }
        }
    }
}

namespace Exp.Failures {
    /** The kind of an error thrown by the app's own code; UNKNOWN for any other error. */
    public Exp.FailureKind kind_of (Error e) {
        if (e is Exp.AppError) return (Exp.FailureKind) e.code;
        if (e is IOError || e is ResolverError || e is TlsError) return Exp.FailureKind.NETWORK;
        return Exp.FailureKind.UNKNOWN;
    }
}
