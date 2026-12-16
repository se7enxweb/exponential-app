// SPDX-License-Identifier: GPL-2.0-or-later
// Tokens and personal API keys only in the Secret Service (libsecret; inside Flatpak through the secret portal).
// Never logged, never in a file of the app (spec 6, 16).

namespace Exp {

    public class Session : Object {
        public string site_id;
        public string access_token = "";
        public string refresh_token = "";
        public int64 expires_at = 0;       // unix seconds; 0 for an API key (does not expire)
        public bool api_key = false;
        public string? user_id = null;
        public string? user_name = null;
        public string? login = null;

        public bool expiring (int64 now = 0) {
            if (api_key || expires_at == 0) return false;
            var t = now != 0 ? now : get_real_time () / 1000000;
            return t >= expires_at - 60;
        }

        public string to_json () {
            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("accessToken").add_string_value (access_token);
            b.set_member_name ("refreshToken").add_string_value (refresh_token);
            b.set_member_name ("expiresAt").add_int_value (expires_at);
            b.set_member_name ("apiKey").add_boolean_value (api_key);
            b.end_object ();
            var g = new Json.Generator ();
            g.set_root (b.get_root ());
            return g.to_data (null);
        }

        public static Session? from_json (string site_id, string? text) {
            if (text == null) return null;
            try {
                var p = new Json.Parser ();
                p.load_from_data (text);
                var o = p.get_root ().get_object ();
                var s = new Session ();
                s.site_id = site_id;
                s.access_token = o.get_string_member_with_default ("accessToken", "");
                s.refresh_token = o.get_string_member_with_default ("refreshToken", "");
                s.expires_at = o.get_int_member_with_default ("expiresAt", 0);
                s.api_key = o.get_boolean_member_with_default ("apiKey", false);
                return s.access_token != "" ? s : null;
            } catch (Error e) {
                return null;
            }
        }
    }

    public class SecretStore : Object {
        Secret.Schema schema;

        public SecretStore (string app_id) {
            schema = new Secret.Schema (app_id + ".Token", Secret.SchemaFlags.NONE,
                                        "site", Secret.SchemaAttributeType.STRING);
        }

        public async Session? load (string site_id) {
            try {
                var text = yield Secret.password_lookup (schema, null, "site", site_id);
                return Session.from_json (site_id, text);
            } catch (Error e) {
                warning ("secret store: %s", e.message);
                return null;
            }
        }

        public async bool save (Session s, string site_name) {
            try {
                return yield Secret.password_store (schema, Secret.COLLECTION_DEFAULT,
                    _("Exponential sign-in for %s").printf (site_name), s.to_json (), null, "site", s.site_id);
            } catch (Error e) {
                warning ("secret store: %s", e.message);
                return false;
            }
        }

        public async void forget (string site_id) {
            try {
                yield Secret.password_clear (schema, null, "site", site_id);
            } catch (Error e) {
                warning ("secret store: %s", e.message);
            }
        }
    }
}
