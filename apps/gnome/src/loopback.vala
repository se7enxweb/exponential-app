// SPDX-License-Identifier: GPL-2.0-or-later
// The loopback redirect of a desktop sign-in (RFC 8252 section 7.3): a tiny HTTP server on 127.0.0.1 that receives
// /oauth/callback. Port 0 lets the system choose a free port (sites with exp_loopback_redirect_any_port); otherwise a
// fixed port the site registered. No widgets: tested by the integration tests.

namespace Exp {

    public class LoopbackReceiver : Object {
        Soup.Server? server = null;
        /** The redirect URI with the port the server really listens on. */
        public string? redirect_uri { get; private set; default = null; }

        /** The query of the callback (code, state or error). */
        public signal void received (string query);

        public string start (uint16 port, string page_text) throws Error {
            stop ();
            server = new Soup.Server ("server-header", "");
            server.add_handler ("/oauth/callback", (s, msg, path, query) => {
                msg.set_status (200, null);
                msg.set_response ("text/html; charset=utf-8", Soup.MemoryUse.COPY,
                    ("<!doctype html><meta charset=utf-8><title>Exponential</title><p style=\"font:16px system-ui;margin:3em\">%s</p>".printf (Markup.escape_text (page_text))).data);
                var q = msg.get_uri ().get_query () ?? "";
                Idle.add (() => { received (q); return false; });
            });
            server.listen (new InetSocketAddress (new InetAddress.loopback (SocketFamily.IPV4), port), 0);
            int actual = port;
            foreach (var u in server.get_uris ()) {
                actual = u.get_port ();
                break;
            }
            redirect_uri = "http://127.0.0.1:%d/oauth/callback".printf (actual);
            return redirect_uri;
        }

        public void stop () {
            if (server != null) {
                server.disconnect ();
                server = null;
            }
            redirect_uri = null;
        }
    }
}
