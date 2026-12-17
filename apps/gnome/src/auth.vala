// SPDX-License-Identifier: GPL-2.0-or-later
// Sign-in with OAuth 2 and PKCE (docs/spec.md, section 6), as a public client, in the system browser:
// redirect to {urlScheme}:/oauth/callback (the desktop file is the scheme's handler; GApplication forwards the URI to
// the running instance), or to a loopback address the site registered, answered by a tiny HTTP server of the app.

namespace Exp {

    public class PendingSignIn : Object {
        public string site_id;
        public string state;
        public string verifier;
        public string redirect_uri;
        public int64 started;
    }

    public class SignIn : Object {
        PendingSignIn? pending = null;
        public string scheme_redirect { get; construct; }

        /** A callback arrived and was exchanged; the session is not stored yet. */
        public signal void completed (string site_id, Session session);
        public signal void failed (string site_id, string message);

        public SignIn (string scheme_redirect) {
            Object (scheme_redirect: scheme_redirect);
        }

        public string redirect_for (Site site) {
            return site.redirect_uri ?? scheme_redirect;
        }

        public const uint16 FIXED_LOOPBACK_PORT = 47913;

        public static bool is_loopback (string redirect) {
            return redirect.has_prefix ("http://127.0.0.1:") || redirect.has_prefix ("http://127.0.0.1/");
        }

        /**
         * Starts a sign-in: discovery (authorize and token end points), the loopback listener when the site uses
         * one, then the system browser. A site that matches loopback redirects on any port (RFC 8252 section 7.3,
         * exp_loopback_redirect_any_port) gets a port the system assigns; otherwise the fixed port 47913.
         */
        public async void start (SiteClient client, Gtk.Window? parent) throws Error {
            client_for_exchange = client;
            var meta = yield client.discover_oauth ();
            var p = new PendingSignIn ();
            p.site_id = client.site.id;
            p.verifier = Pkce.new_verifier ();
            p.state = Pkce.new_state ();
            p.redirect_uri = redirect_for (client.site);
            p.started = get_real_time () / 1000000;
            if (is_loopback (p.redirect_uri)) {
                var port = meta.loopback_any_port ? 0 : configured_port (p.redirect_uri);
                p.redirect_uri = start_loopback (port);
            } else {
                stop_loopback ();
            }
            pending = p;
            var launcher = new Gtk.UriLauncher (client.authorize_url (p.redirect_uri, p.state, Pkce.challenge (p.verifier)));
            yield launcher.launch (parent, null);
        }

        static uint16 configured_port (string redirect) {
            try {
                var port = Uri.parse (redirect, UriFlags.NONE).get_port ();
                return port > 0 ? (uint16) port : FIXED_LOOPBACK_PORT;
            } catch (Error e) {
                return FIXED_LOOPBACK_PORT;
            }
        }

        LoopbackReceiver? receiver = null;

        /** Listens on 127.0.0.1 (port 0: the system chooses) and gives the redirect URI with the real port. */
        string start_loopback (uint16 port) throws Error {
            stop_loopback ();
            receiver = new LoopbackReceiver ();
            var redirect = receiver.start (port, _("You are signed in. You can close this window and return to the app."));
            receiver.received.connect ((q) => handle_callback (redirect + "?" + q));
            return redirect;
        }

        void stop_loopback () {
            if (receiver != null) {
                receiver.stop ();
                receiver = null;
            }
        }

        /** True when the URI is the redirect of a sign-in in progress (and it was taken care of). */
        public bool handle_callback (string uri) {
            if (pending == null) return false;
            var r = Route.parse (uri.has_prefix ("http") ? uri.substring (uri.index_of ("/oauth/")) : uri,
                                 scheme_redirect.substring (0, scheme_redirect.index_of_char (':')));
            if (r.kind != RouteKind.OAUTH_CALLBACK) return false;
            var p = pending;
            pending = null;
            stop_loopback ();
            var error = r.param ("error");
            if (error != null) {
                failed (p.site_id, error == "access_denied"
                    ? _("The site did not allow the sign-in. Your account may need the permission to use apps (OAuth / Authorize).")
                    : _("The sign-in was refused: %s").printf (r.param ("error_description") ?? error));
                return true;
            }
            if (r.param ("state") != p.state) {
                failed (p.site_id, _("The sign-in answer did not match the request and was ignored."));
                return true;
            }
            var code = r.param ("code");
            if (code == null || code == "") {
                failed (p.site_id, _("The site sent no sign-in code."));
                return true;
            }
            exchange.begin (p, code);
            return true;
        }

        public SiteClient? client_for_exchange = null;

        async void exchange (PendingSignIn p, string code) {
            var client = client_for_exchange;
            if (client == null || client.site.id != p.site_id) {
                failed (p.site_id, _("The site of the sign-in is no longer open."));
                return;
            }
            var form = new HashTable<string, string> (str_hash, str_equal);
            form.insert ("grant_type", "authorization_code");
            form.insert ("client_id", client.site.client_id);
            form.insert ("code", code);
            form.insert ("redirect_uri", p.redirect_uri);
            form.insert ("code_verifier", p.verifier);
            try {
                var session = yield client.token_request (form);
                completed (p.site_id, session);
            } catch (Error e) {
                failed (p.site_id, e.message);
            }
        }

        public void cancel () {
            pending = null;
            stop_loopback ();
        }

        public bool in_progress () {
            return pending != null;
        }
    }
}
