/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* What one file or folder has been, newest first, with any version a click from coming back */
public class Strata.HistoryDialog : Granite.Dialog {
    public Client client { get; construct; }
    /* Relative to the home folder; "" when the item is not inside it */
    public string path { get; construct; }
    public string label_name { get; construct; }

    private Gtk.ListBox rows;
    private Gtk.Stack stack;
    private Gtk.Widget open_button;
    private Gtk.Label problem;
    private Version[] versions = {};

    public HistoryDialog (Client client, string path, string label_name) {
        Object (client: client, path: path, label_name: label_name);
    }

    /* The path inside the home folder that a file really is, also when the sandbox was only handed a stand-in for it */
    public static string relative_to_home (File file) {
        var real = file.get_path () ?? "";
        try {
            var info = file.query_info ("xattr::document-portal.host-path", FileQueryInfoFlags.NONE);
            real = info.get_attribute_string ("xattr::document-portal.host-path") ?? real;
        } catch (Error e) {
            debug (e.message);
        }
        return Paths.inside (real, Environment.get_home_dir ());
    }

    construct {
        title = _("History of “%s”").printf (label_name);
        set_default_size (480, 420);

        var heading = new Gtk.Label (label_name) { xalign = 0, ellipsize = MIDDLE };
        heading.add_css_class ("title-4");
        var folder = path.contains ("/") ? path.substring (0, path.last_index_of ("/")) : "";
        var where = new Gtk.Label (path == "" ? "" : (folder == "" ? _("Home") : _("Home") + " › " + folder.replace ("/", " › "))) {
            xalign = 0,
            ellipsize = MIDDLE
        };
        where.add_css_class (Granite.CssClass.DIM);

        rows = new Gtk.ListBox () { selection_mode = SINGLE, show_separators = true };
        rows.add_css_class (Granite.CssClass.CARD);
        rows.row_selected.connect ((row) => {
            open_button.sensitive = row != null && row.get_index () > 0 && versions[row.get_index () - 1].present;
        });

        var spinner = new Gtk.Spinner () { spinning = true, halign = CENTER, valign = CENTER };
        var none = new Gtk.Label (path == ""
            ? _("Only items in your home folder have a history.")
            : _("No snapshot has this item yet.")) { wrap = true, justify = CENTER };
        none.add_css_class (Granite.CssClass.DIM);

        stack = new Gtk.Stack () { vexpand = true };
        stack.add_named (spinner, "loading");
        stack.add_named (none, "none");
        stack.add_named (new Gtk.ScrolledWindow () { child = rows, hscrollbar_policy = NEVER }, "versions");

        problem = new Gtk.Label ("") { wrap = true, xalign = 0, max_width_chars = 40 };

        var box = new Gtk.Box (VERTICAL, 6) { margin_start = 12, margin_end = 12 };
        box.append (heading);
        box.append (where);
        box.append (stack);
        box.append (problem);
        get_content_area ().append (box);

        open_button = add_button (_("Open in Files"), Gtk.ResponseType.APPLY);
        open_button.sensitive = false;
        add_button (_("Close"), Gtk.ResponseType.CLOSE);
        response.connect ((id) => {
            if (id == Gtk.ResponseType.CLOSE) {
                close ();
            } else if (id == Gtk.ResponseType.APPLY) {
                open.begin ();
            }
        });

        load.begin ();
    }

    private async void load () {
        if (path == "") {
            stack.visible_child_name = "none";
            return;
        }
        stack.visible_child_name = "loading";
        Version current;
        try {
            versions = yield client.history (path, out current);
        } catch (Error e) {
            stack.visible_child_name = "none";
            fail (e);
            return;
        }
        rows.remove_all ();
        if (versions.length == 0) {
            stack.visible_child_name = "none";
            return;
        }
        rows.append (row (current, true, null));
        for (var i = 0; i < versions.length; i++) {
            rows.append (row (versions[i], false, versions[i].present && !versions[i].current ? versions[i].name : null));
        }
        stack.visible_child_name = "versions";
    }

    private Gtk.ListBoxRow row (Version version, bool is_now, string? restore_from) {
        var when = new Gtk.Label (is_now ? _("Now") : version.when ()) { xalign = 0 };
        var text = new Gtk.Box (VERTICAL, 2) { hexpand = true };
        text.append (when);
        var detail = new Gtk.Label (version.detail (is_now)) { xalign = 0, wrap = true };
        detail.add_css_class (Granite.CssClass.DIM);
        detail.add_css_class ("caption");
        text.append (detail);

        var box = new Gtk.Box (HORIZONTAL, 12) { margin_top = 6, margin_bottom = 6, margin_start = 12, margin_end = 6 };
        box.append (text);
        if (restore_from != null) {
            var restore = new Gtk.Button.with_label (_("Restore")) { valign = CENTER };
            restore.clicked.connect (() => restore_version.begin (restore, restore_from));
            box.append (restore);
        }
        return new Gtk.ListBoxRow () { child = box, selectable = !is_now };
    }

    private async void restore_version (Gtk.Button button, string snapshot) {
        button.sensitive = false;
        string kept;
        try {
            kept = yield client.restore (snapshot, path);
        } catch (Error e) {
            button.sensitive = true;
            fail (e);
            return;
        }
        problem.remove_css_class (Granite.CssClass.ERROR);
        problem.label = kept == "" ? _("Restored") : _("Restored. What was there before is kept as “%s”.").printf (kept);
        yield load ();
    }

    /* Files, at the folder of the chosen version */
    private async void open () {
        var version = versions[rows.get_selected_row ().get_index () - 1];
        var folder = path.contains ("/") ? path.substring (0, path.last_index_of ("/")) : "";
        try {
            yield client.browse_folder (version.name, version.kind_of == "folder" ? path : folder);
        } catch (Error e) {
            fail (e);
        }
    }

    private void fail (Error e) {
        problem.add_css_class (Granite.CssClass.ERROR);
        problem.label = e.message;
    }
}
