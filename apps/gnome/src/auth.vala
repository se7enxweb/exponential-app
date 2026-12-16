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
        Soup.Server? loopback = null;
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

        /** The authorize address of the site for a new sign-in (also used by the tests). */
        public string authorize_url (Site site, out PendingSignIn p) {
            p = new PendingSignIn ();
            p.site_id = site.id;
            p.verifier = Pkce.new_verifier ();
            p.state = Pkce.new_state ();
            p.redirect_uri = redirect_for (site);
            p.started = get_real_time () / 1000000;
            var base_url = site.base_url;
            while (base_url.has_suffix ("/")) base_url = base_url.substring (0, base_url.length - 1);
            return "%s/oauth/authorize?response_type=code&client_id=%s&redirect_uri=%s&state=%s&code_challenge=%s&code_challenge_method=S256".printf (
                base_url, Uri.escape_string (site.client_id, null, false), Uri.escape_string (p.redirect_uri, null, false),
                Uri.escape_string (p.state, null, false), Pkce.challenge (p.verifier));
        }

        public async void start (Site site, Gtk.Window? parent) throws Error {
            PendingSignIn p;
            var url = authorize_url (site, out p);
            pending = p;
            if (p.redirect_uri.has_prefix ("http://127.0.0.1:") || p.redirect_uri.has_prefix ("http://localhost:")) start_loopback (p.redirect_uri);
            var launcher = new Gtk.UriLauncher (url);
            yield launcher.launch (parent, null);
        }

        void start_loopback (string redirect) throws Error {
            stop_loopback ();
            var uri = Uri.parse (redirect, UriFlags.NONE);
            var path = uri.get_path ();
            loopback = new Soup.Server ("server-header", "");
            loopback.add_handler (path, (server, msg, p, query) => {
                var page = _("You are signed in. You can close this window and return to the app.");
                msg.set_status (200, null);
                msg.set_response ("text/html; charset=utf-8", Soup.MemoryUse.COPY,
                    ("<!doctype html><meta charset=utf-8><title>Exponential</title><p style=\"font:16px system-ui;margin:3em\">%s</p>".printf (Markup.escape_text (page))).data);
                var full = redirect + "?" + (msg.get_uri ().get_query () ?? "");
                Idle.add (() => { handle_callback (full); return false; });
            });
            loopback.listen_local (uri.get_port (), Soup.ServerListenOptions.IPV4_ONLY);
        }

        void stop_loopback () {
            if (loopback != null) {
                loopback.disconnect ();
                loopback = null;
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
