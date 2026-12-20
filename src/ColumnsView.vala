/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* Files' column view: each opened folder gets a column of its own, beside its parent */
public class Strata.ColumnsView : Gtk.Box {
    private class Column {
        public string path;
        public GLib.ListStore store = new GLib.ListStore (typeof (Entry));
        public Gtk.CustomFilter filter;
        public Gtk.MultiSelection selection;
        public Gtk.Box widget;
        /* The folder whose column follows this one, to be marked as selected once the list arrives */
        public string next = "";
    }

    public Client client { get; construct; }
    public bool changed_only = false;
    public string query = "";

    /* The folder of the column that was last selected in, which is what Restore acts on */
    public string active_folder { owned get { return active == null ? "" : active.path; } }
    public Gtk.SelectionModel? active_selection { owned get { return active == null ? null : active.selection; } }

    public signal void navigate (string folder);
    public signal void selection_changed ();
    public signal void menu_requested (Gtk.Widget from, double x, double y);
    public signal void failed (Error e);

    private GenericArray<Column> columns = new GenericArray<Column> ();
    private Column? active;
    private string snapshot = "";
    private bool marking = false;

    public ColumnsView (Client client) {
        Object (client: client, orientation: Gtk.Orientation.HORIZONTAL, spacing: 0);
    }

    public void clear () {
        foreach (unowned var column in columns.data) {
            remove (column.widget);
        }
        columns = new GenericArray<Column> ();
        active = null;
    }

    public void open (string snapshot_name, string folder) {
        if (snapshot_name != snapshot) {
            clear ();
            snapshot = snapshot_name;
        }

        string[] paths = { "" };
        var so_far = "";
        foreach (unowned var part in folder.split ("/")) {
            if (part != "") {
                so_far = so_far == "" ? part : so_far + "/" + part;
                paths += so_far;
            }
        }

        // Columns that are already right stay as they are, with their scrolling and selection
        var keep = 0;
        while (keep < columns.length && keep < paths.length && columns[keep].path == paths[keep]) {
            keep++;
        }
        while (columns.length > keep) {
            var last = columns[columns.length - 1];
            if (last == active) {
                active = null;
            }
            remove (last.widget);
            columns.remove_index (columns.length - 1);
        }
        for (var i = keep; i < paths.length; i++) {
            add_column (paths[i]);
        }
        for (var i = 0; i < columns.length; i++) {
            columns[i].next = i + 1 < columns.length ? Path.get_basename (columns[i + 1].path) : "";
            mark (columns[i]);
        }
        if (active == null) {
            active = columns[columns.length - 1];
        }
        refilter ();
        selection_changed ();
    }

    public void refilter () {
        foreach (unowned var column in columns.data) {
            column.filter.changed (DIFFERENT);
        }
    }

    private void mark (Column column) {
        if (column.next == "") {
            return;
        }
        marking = true;
        for (uint i = 0; i < column.selection.get_n_items (); i++) {
            var entry = (Entry) column.selection.get_item (i);
            if (entry.name == column.next && !column.selection.is_selected (i)) {
                column.selection.select_item (i, true);
            }
        }
        marking = false;
    }

    private void add_column (string path) {
        var column = new Column ();
        column.path = path;
        column.filter = new Gtk.CustomFilter ((object) => {
            var entry = (Entry) object;
            // Searching narrows the deepest folder; its parents keep showing the way to it
            var last = columns.length > 0 && columns[columns.length - 1].path == path;
            return (!changed_only || entry.status != "same")
                && (!last || query == "" || entry.name.casefold ().contains (query));
        });
        var sorter = new Gtk.CustomSorter ((a, b) => Entry.compare ((Entry) a, (Entry) b));
        column.selection = new Gtk.MultiSelection (
            new Gtk.SortListModel (new Gtk.FilterListModel (column.store, column.filter), sorter)
        );

        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((object) => {
            var box = new Gtk.Box (HORIZONTAL, 9) { margin_top = 3, margin_bottom = 3, margin_start = 6 };
            box.append (new Gtk.Image () { pixel_size = 24 });
            box.append (new Gtk.Label ("") { xalign = 0, ellipsize = MIDDLE, hexpand = true });
            var change = new Gtk.Label ("");
            change.add_css_class (Granite.CssClass.DIM);
            change.add_css_class ("caption");
            box.append (change);
            box.append (new Gtk.Image.from_icon_name ("pan-end-symbolic"));
            var cell = (Gtk.ListItem) object;
            cell.child = box;

            var click = new Gtk.GestureClick () { button = Gdk.BUTTON_SECONDARY };
            click.pressed.connect ((n, x, y) => {
                if (!column.selection.is_selected (cell.position)) {
                    column.selection.select_item (cell.position, true);
                }
                active = column;
                menu_requested (box, x, y);
            });
            box.add_controller (click);
        });
        factory.bind.connect ((object) => {
            var cell = (Gtk.ListItem) object;
            var entry = (Entry) cell.item;
            var image = (Gtk.Image) ((Gtk.Box) cell.child).get_first_child ();
            image.gicon = entry.icon ();
            var name = (Gtk.Label) image.get_next_sibling ();
            name.label = entry.name;
            name.tooltip_text = entry.name;
            var change = (Gtk.Label) name.get_next_sibling ();
            change.label = entry.change ();
            change.get_next_sibling ().opacity = entry.kind == "folder" ? 1 : 0;
        });

        var list = new Gtk.ListView (column.selection, factory) { enable_rubberband = true };
        list.add_css_class ("file-column");
        column.selection.selection_changed.connect (() => {
            if (marking) {
                return;
            }
            active = column;
            var bits = column.selection.get_selection ();
            Entry? only = bits.get_size () == 1 ? (Entry) column.selection.get_item (bits.get_nth (0)) : null;
            if (only != null && only.kind == "folder") {
                navigate (path == "" ? only.name : path + "/" + only.name);
            } else {
                navigate (path);
            }
            selection_changed ();
        });

        column.widget = new Gtk.Box (HORIZONTAL, 0);
        column.widget.append (new Gtk.ScrolledWindow () { child = list, hscrollbar_policy = NEVER, width_request = 220 });
        column.widget.append (new Gtk.Separator (VERTICAL));
        append (column.widget);
        columns.add (column);
        load.begin (column);
    }

    private async void load (Column column) {
        GenericArray<Entry> entries;
        try {
            entries = yield client.list (snapshot, column.path);
        } catch (Error e) {
            failed (e);
            return;
        }
        foreach (unowned var entry in entries.data) {
            column.store.append (entry);
        }
        mark (column);
    }
}
