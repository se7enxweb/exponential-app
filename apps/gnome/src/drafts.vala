// SPDX-License-Identifier: GPL-2.0-or-later
// What the site can do (spec 15) and the writes of drafts (spec E1-E3): the set editorial (REST) when the site has
// it on, the GraphQL mutations of contract/graphql otherwise. No widgets: the integration tests use it as it is.

namespace Exp {

    public class Capabilities : Object {
        public Exponential.Version? version = null;
        public GenericSet<string> sets = new GenericSet<string> (str_hash, str_equal);
        public GenericSet<string> operations = new GenericSet<string> (str_hash, str_equal);
        public bool graphql = false;
        public bool anonymous = true;
        public string? user_id = null;
        public string? user_name = null;
        public string? login = null;
        public string? siteaccess = null;
        public string[] languages = {};
        public int64 root_node_id = 2;
        public HashTable<string, string> access = new HashTable<string, string> (str_hash, str_equal);
        public GenericArray<string> notes = new GenericArray<string> ();
        /** The set editorial is on: writes go through its REST operations (spec 5.2). */
        public bool editorial = false;
        /** editorial.capabilities: updateDraft and discardDraft work (DraftEditing); null while unknown. */
        public bool? draft_editing = null;
        public bool edit_locks = false;
        /** The largest upload the site takes, in bytes; 0 while unknown. */
        public int64 max_upload_size = 0;

        public void read_editorial_capabilities (Json.Node n) {
            if (n.get_node_type () != Json.NodeType.OBJECT) return;
            var o = n.get_object ();
            if (o.has_member ("draftEditing")) draft_editing = o.get_boolean_member ("draftEditing");
            edit_locks = o.get_boolean_member_with_default ("editLocks", false);
            max_upload_size = o.get_int_member_with_default ("maxUploadSize", 0);
            if (o.has_member ("languages") && o.get_member ("languages").get_node_type () == Json.NodeType.ARRAY && languages.length == 0) {
                string[] l = {};
                o.get_array_member ("languages").foreach_element ((a, i, e) => l += e.get_string ());
                languages = l;
            }
        }

        public bool has_op (string id) {
            return operations.contains (id);
        }

        public bool allowed (string function) {
            var v = access.lookup (function);
            return v == "yes" || v == "limited";
        }

        public bool editor_available (bool signed_in) {
            if (!signed_in || !graphql || anonymous) return false;
            if (access.size () > 0) return allowed ("content/create") || allowed ("content/edit");
            return true;
        }

        public bool admin_available (bool signed_in) {
            if (!signed_in) return false;
            if (allowed ("setup/managecache") || allowed ("setup/system_info") || allowed ("user/read")) return true;
            foreach (var s in new string[] { "health.status", "notifications.list", "cache.status", "analytics.publishing", "editorial.inbox", "users.list" })
                if (has_op (s)) return true;
            return false;
        }

        /** Reads the answer of /operations: {"sets":[{"set":..}], "operations":[{"id":..}]}. */
        public void read_operations (Json.Node n) {
            if (n.get_node_type () != Json.NodeType.OBJECT) return;
            var o = n.get_object ();
            if (o.has_member ("sets") && o.get_member ("sets").get_node_type () == Json.NodeType.ARRAY)
                o.get_array_member ("sets").foreach_element ((a, i, e) => {
                    if (e.get_node_type () == Json.NodeType.OBJECT && e.get_object ().has_member ("set")) sets.add (e.get_object ().get_string_member ("set"));
                });
            if (o.has_member ("operations") && o.get_member ("operations").get_node_type () == Json.NodeType.ARRAY)
                o.get_array_member ("operations").foreach_element ((a, i, e) => {
                    if (e.get_node_type () == Json.NodeType.OBJECT && e.get_object ().has_member ("id")) operations.add (e.get_object ().get_string_member ("id"));
                });
        }

        /** Reads access.check: {"functions":{"content/create":"yes",...}} or [{"function":..,"access":..}]. */
        public void read_access (Json.Node n) {
            Json.Node? list = n;
            if (n.get_node_type () == Json.NodeType.OBJECT) {
                var o = n.get_object ();
                foreach (var key in new string[] { "functions", "results", "items", "checks" })
                    if (o.has_member (key)) { list = o.get_member (key); break; }
            }
            if (list.get_node_type () == Json.NodeType.OBJECT) {
                list.get_object ().foreach_member ((o, k, v) => {
                    if (v.get_node_type () == Json.NodeType.VALUE) access.insert (k, v.get_string () ?? "");
                    else if (v.get_node_type () == Json.NodeType.OBJECT && v.get_object ().has_member ("access"))
                        access.insert (k, v.get_object ().get_string_member ("access"));
                });
            } else if (list.get_node_type () == Json.NodeType.ARRAY) {
                list.get_array ().foreach_element ((a, i, e) => {
                    if (e.get_node_type () != Json.NodeType.OBJECT) return;
                    var eo = e.get_object ();
                    var f = eo.has_member ("function") ? eo.get_string_member ("function")
                          : (eo.has_member ("module") && eo.has_member ("name") ? eo.get_string_member ("module") + "/" + eo.get_string_member ("name") : null);
                    var v = eo.has_member ("access") ? eo.get_string_member ("access") : (eo.has_member ("result") ? eo.get_string_member ("result") : null);
                    if (f != null && v != null) access.insert (f, v);
                });
            }
        }
    }

    /** One field to write: its value, and a file when it has one. */
    public class FieldInput : Object {
        public string identifier;
        public string value;
        public string? format;
        public File? file;
        public string? mime;
    }

    /** The mutations of a draft, shared by the edit page and the pending saves (spec 8). */
    int64 num (Json.Object o, string name, int64 fallback = 0) {
        if (!o.has_member (name)) return fallback;
        var n = o.get_member (name);
        if (n.get_node_type () != Json.NodeType.VALUE) return fallback;
        if (n.get_value_type () == typeof (int64)) return n.get_int ();
        if (n.get_value_type () == typeof (string)) return int64.parse (n.get_string ());
        return fallback;
    }

    public class DraftSaver : Object {
        public SiteClient client { get; construct; }
        public Capabilities caps { get; construct; }
        public Store store { get; construct; }
        /** contract/graphql/content.graphql */
        public string document { get; construct; }

        public DraftSaver (SiteClient client, Capabilities caps, Store store, string document) {
            Object (client: client, caps: caps, store: store, document: document);
        }

        Json.Object variables_with_fields (GenericArray<FieldInput> fields, out string[] paths, out File[] files, out string[] mimes) {
            var v = new Json.Object ();
            var arr = new Json.Array ();
            string[] p = {};
            File[] f = {};
            string[] m = {};
            for (int i = 0; i < fields.length; i++) {
                var fi = fields[i];
                var o = new Json.Object ();
                o.set_string_member ("identifier", fi.identifier);
                o.set_string_member ("value", fi.value);
                if (fi.format != null) o.set_string_member ("format", fi.format);
                if (fi.file != null) {
                    o.set_null_member ("upload");
                    p += "variables.fields.%d.upload".printf (i);
                    f += fi.file;
                    m += fi.mime ?? "application/octet-stream";
                }
                arr.add_object_element (o);
            }
            v.set_array_member ("fields", arr);
            paths = p; files = f; mimes = m;
            return v;
        }

        async Json.Object run (string operation, Json.Object v, string[] paths, File[] files, string[] mimes) throws Error {
            var doc = document;
            if (files.length > 0) return yield client.graphql_upload (doc, operation, v, paths, files, mimes, null);
            return yield client.graphql (doc, operation, v);
        }

        /** Saves the draft: creates the content on the first save, else a new or updated draft version. */
        public async Json.Object save (DraftRef d, GenericArray<FieldInput> fields, bool publish) throws Error {
            if (caps.editorial) return yield save_editorial (d, fields, publish);
            string[] paths; File[] files; string[] mimes;
            var v = variables_with_fields (fields, out paths, out files, out mimes);
            if (d.language != "") v.set_string_member ("language", d.language);
            Json.Object r;
            if (d.content_id == 0) {
                v.set_int_member ("parentId", d.parent_location_id);
                v.set_string_member ("classIdentifier", d.class_identifier);
                v.set_string_member ("remoteId", "app-" + d.local_id);
                v.set_boolean_member ("publish", publish);
                r = (yield run ("CreateContent", v, paths, files, mimes)).get_object_member ("createContent");
            } else if (!publish && d.version > 0 && !d.local_only) {
                v.set_int_member ("id", d.content_id);
                v.set_int_member ("version", d.version);
                try {
                    r = (yield run ("UpdateDraft", v, paths, files, mimes)).get_object_member ("updateDraft");
                } catch (Error e) {
                    var k = Failures.kind_of (e);
                    if (k == FailureKind.BAD_INPUT || k == FailureKind.CONFLICT || k == FailureKind.NETWORK || k == FailureKind.UNAUTHORIZED) throw e;
                    // DraftEditing is off on the site (G4): every save is a new version
                    v.remove_member ("version");
                    v.set_boolean_member ("publish", false);
                    r = (yield run ("UpdateContent", v, paths, files, mimes)).get_object_member ("updateContent");
                }
            } else {
                v.set_int_member ("id", d.content_id);
                v.set_boolean_member ("publish", publish);
                r = (yield run ("UpdateContent", v, paths, files, mimes)).get_object_member ("updateContent");
            }
            apply (d, r);
            return r;
        }

        public async Json.Object publish_draft (DraftRef d, int64 expected) throws Error {
            if (caps.editorial) {
                var r = yield publish_editorial (d);
                apply (d, r);
                return r;
            }
            var v = new Json.Object ();
            v.set_int_member ("id", d.content_id);
            v.set_int_member ("version", d.version);
            if (expected > 0) v.set_int_member ("expectedVersion", expected);
            var r = (yield client.graphql (document, "PublishDraft", v)).get_object_member ("publishDraft");
            apply (d, r);
            return r;
        }

        public async void discard (DraftRef d) throws Error {
            if (d.content_id == 0 || d.version == 0 || d.local_only) return;
            if (caps.editorial) {
                // works without DraftEditing
                yield client.operation ("POST", "/editorial/objects/%lld/versions/%lld/discard".printf (d.content_id, d.version));
                return;
            }
            var v = new Json.Object ();
            v.set_int_member ("id", d.content_id);
            v.set_int_member ("version", d.version);
            yield client.graphql (document, "DiscardDraft", v);
        }

        // ---------- the set editorial (REST) ----------

        static Json.Node fields_node (GenericArray<FieldInput> fields) {
            var b = new Json.Builder ();
            b.begin_array ();
            foreach (var f in fields.data) {
                if (f.file != null) continue;
                b.begin_object ();
                b.set_member_name ("identifier").add_string_value (f.identifier);
                b.set_member_name ("value").add_string_value (f.value);
                if (f.format != null) b.set_member_name ("format").add_string_value (f.format);
                b.end_object ();
            }
            b.end_array ();
            return b.get_root ();
        }

        static Json.Array fields_array (GenericArray<FieldInput> fields) {
            return fields_node (fields).get_array ();
        }

        /**
         * Saves through the set editorial: create (POST /editorial/content) or a draft of the user
         * (POST /editorial/objects/{id}/drafts), the field values with GraphQL (updateDraft with DraftEditing,
         * otherwise updateContent publish:false; there is no REST operation for writing fields into an existing
         * draft), files through /media/uploads with their alternative text, then publish when asked.
         */
        async Json.Object save_editorial (DraftRef d, GenericArray<FieldInput> fields, bool publish) throws Error {
            // refuse a file that is too large before anything is written
            foreach (var f in fields.data) {
                if (f.file == null || caps.max_upload_size <= 0) continue;
                var info = yield f.file.query_info_async ("standard::size", FileQueryInfoFlags.NONE, Priority.DEFAULT, null);
                if (info.get_size () > caps.max_upload_size) {
                    var fail = new Failure ();
                    fail.kind = FailureKind.BAD_INPUT;
                    fail.field = f.identifier;
                    fail.detail = _("The file is too large (%s); the site takes at most %s.").printf (
                        format_size ((uint64) info.get_size ()), format_size ((uint64) caps.max_upload_size));
                    client.last_failure = fail;
                    throw fail.to_error ();
                }
            }
            int64 node_id = 0;
            if (d.content_id == 0) {
                var b = new Json.Builder ();
                b.begin_object ();
                b.set_member_name ("parentNodeId").add_int_value (d.parent_location_id);
                b.set_member_name ("classIdentifier").add_string_value (d.class_identifier);
                b.set_member_name ("fields").add_value (fields_node (fields));
                if (d.language != "") b.set_member_name ("language").add_string_value (d.language);
                b.set_member_name ("remoteId").add_string_value ("app-" + d.local_id);
                b.set_member_name ("publish").add_boolean_value (false);
                b.end_object ();
                var r = (yield client.operation ("POST", "/editorial/content", b.get_root ())).get_object ();
                node_id = num (r, "nodeId");
                apply (d, r);
            } else if (caps.draft_editing == true) {
                if (d.version == 0 || d.local_only) {
                    var b = new Json.Builder ();
                    b.begin_object ();
                    if (d.language != "") b.set_member_name ("language").add_string_value (d.language);
                    b.end_object ();
                    var dv = (yield client.operation ("POST", "/editorial/objects/%lld/drafts".printf (d.content_id), b.get_root ())).get_object ();
                    d.version = num (dv, "version");
                    d.local_only = false;
                }
                var v = new Json.Object ();
                v.set_int_member ("id", d.content_id);
                v.set_int_member ("version", d.version);
                v.set_array_member ("fields", fields_array (fields));
                if (d.language != "") v.set_string_member ("language", d.language);
                var r = (yield client.graphql (document, "UpdateDraft", v)).get_object_member ("updateDraft");
                node_id = num (r, "nodeId");
                apply (d, r);
            } else {
                var v = new Json.Object ();
                v.set_int_member ("id", d.content_id);
                v.set_array_member ("fields", fields_array (fields));
                if (d.language != "") v.set_string_member ("language", d.language);
                v.set_boolean_member ("publish", false);
                var r = (yield client.graphql (document, "UpdateContent", v)).get_object_member ("updateContent");
                node_id = num (r, "nodeId");
                apply (d, r);
            }
            foreach (var f in fields.data) {
                if (f.file == null) continue;
                try {
                    yield client.upload_to_draft (d.content_id, d.version, f.identifier, d.language != "" ? d.language : null,
                                                  f.file, f.mime ?? "application/octet-stream", f.value, caps.max_upload_size);
                } catch (Error e) {
                    var fail = Failure.from_http (400, null, null, null);
                    fail.field = f.identifier;
                    fail.detail = e.message;
                    client.last_failure = fail;
                    throw e;
                }
            }
            Json.Object result;
            if (publish) {
                result = yield publish_editorial (d);
            } else {
                result = new Json.Object ();
                result.set_string_member ("status", "DRAFT");
                result.set_int_member ("contentId", d.content_id);
                result.set_int_member ("version", d.version);
            }
            if (node_id > 0 && !result.has_member ("nodeId")) result.set_int_member ("nodeId", node_id);
            apply (d, result);
            return result;
        }

        /** POST /editorial/objects/{id}/versions/{v}/publish; the answer in the shape of the GraphQL mutations. */
        async Json.Object publish_editorial (DraftRef d) throws Error {
            var r = (yield client.operation ("POST", "/editorial/objects/%lld/versions/%lld/publish".printf (d.content_id, d.version))).get_object ();
            var out_ = new Json.Object ();
            var status = r.get_string_member_with_default ("status", "").up ();
            if (r.get_boolean_member_with_default ("deferred", false)) status = "SCHEDULED";
            out_.set_string_member ("status", status);
            out_.set_int_member ("contentId", num (r, "objectId", d.content_id));
            out_.set_int_member ("version", num (r, "version", d.version));
            return out_;
        }

        void apply (DraftRef d, Json.Object r) {
            if (r.has_member ("contentId") && !r.get_member ("contentId").is_null ()) d.content_id = r.get_int_member ("contentId");
            if (r.has_member ("version") && !r.get_member ("version").is_null ()) d.version = r.get_int_member ("version");
            d.local_only = false;
            d.pending_save = false;
            d.modified = get_real_time () / 1000000;
        }

        /** Sends the saves that waited for a connection, in order (spec 8). Publish is never queued. */
        public async int flush_pending () {
            int n = 0;
            if (client.session == null) return 0;
            var pending = store.drafts_of (client.site.id);
            foreach (var d in pending.data) {
                if (!d.pending_save || d.form == null) continue;
                var fields = new GenericArray<FieldInput> ();
                foreach (var k in d.form.get_members ()) {
                    var fi = new FieldInput ();
                    fi.identifier = k;
                    var fo = d.form.get_object_member (k);
                    fi.value = fo.get_string_member_with_default ("value", "");
                    var fmt = fo.get_string_member_with_default ("format", "");
                    fi.format = fmt != "" ? fmt : null;
                    if (fo.get_boolean_member_with_default ("send", true)) fields.add (fi);
                }
                try {
                    yield save (d, fields, false);
                    n++;
                } catch (Error e) {
                    break;
                }
            }
            if (n > 0) store.save ();
            return n;
        }
    }

}
