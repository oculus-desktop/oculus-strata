/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* Snapshots in the sidebar, the chosen one browsed like a folder in Files */
public class Strata.MainWindow : Gtk.ApplicationWindow {
    /* What Files' list and location bar look like, the same as Archives */
    private const string STYLE = """
        /* The stylesheet draws no selection on a plain list in a sidebar */
        list.snapshot-list > row:selected {
            background: alpha(@accent_color, 0.3);
        }

        columnview.file-list > header > button {
            border-radius: 0;
            border-right: 1px solid alpha(currentColor, 0.15);
            border-bottom: 1px solid alpha(currentColor, 0.2);
            background-image: linear-gradient(to bottom, alpha(currentColor, 0), alpha(currentColor, 0.05));
            padding: 3px 9px;
            font-weight: 600;
        }

        columnview.file-list > header > button:last-child {
            border-right: none;
        }

        columnview.file-list > listview > row > cell {
            padding: 3px 3px;
        }

        columnview.file-list > listview > row:selected {
            background: alpha(currentColor, 0.14);
        }

        listview.file-column > row:selected {
            background: alpha(currentColor, 0.14);
        }

        gridview.file-grid {
            padding: 12px;
        }

        gridview.file-grid > child {
            border-radius: 6px;
            padding: 6px;
        }

        gridview.file-grid > child:selected {
            background: alpha(currentColor, 0.14);
        }

        .location-bar stack button {
            background: none;
            border: none;
            box-shadow: none;
            min-height: 0;
            padding: 0 6px;
            margin: 0;
            font-weight: normal;
        }

        .location-bar stack button:hover,
        .location-bar stack button:checked {
            background: alpha(currentColor, 0.08);
        }
    """;

    public Client client { get; construct; }

    private Settings settings = new Settings ("com.oculusdesktop.strata");
    private Status? status;
    private Snapshot? selected;
    /* Which snapshot the file list is showing */
    private string shown = "";
    private string folder = "";
    private string[] back_stack = {};
    private string[] forward_stack = {};

    private GLib.ListStore store = new GLib.ListStore (typeof (Entry));
    private Gtk.CustomFilter filter;
    private Gtk.MultiSelection selection;
    private Gtk.ColumnView view;

    private Gtk.HeaderBar header;
    private LocationBar location_bar;
    private ColumnsView columns;
    private Gtk.Stack views;
    /* Header buttons that only mean something while a snapshot is shown */
    private Gtk.Widget[] browsing = {};
    private Gtk.SearchBar search_bar;
    private Gtk.SearchEntry search_entry;
    private Gtk.ToggleButton search_button;
    private Gtk.Button restore_button;
    private Gtk.Stack stack;
    private Gtk.ListBox snapshot_list;
    private Gtk.Label empty_label;
    private Gtk.Label free_label;
    private Gtk.Label next_label;
    private Gtk.InfoBar rollback_bar;
    private Granite.Toast toast;
    private Gtk.PopoverMenu snapshot_menu;
    private Gtk.PopoverMenu file_menu;

    public MainWindow (Gtk.Application application, Client client) {
        Object (application: application, client: client, title: _("Strata"));
    }

    static construct {
        var provider = new Gtk.CssProvider ();
        provider.load_from_string (STYLE);
        Gtk.StyleContext.add_provider_for_display (
            Gdk.Display.get_default (), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        );
    }

    construct {
        add_actions ();
        build_header ();

        var panes = new Gtk.Paned (HORIZONTAL) {
            start_child = build_sidebar (),
            end_child = build_files (),
            resize_start_child = false,
            shrink_start_child = false,
            shrink_end_child = false
        };
        settings.bind ("sidebar-width", panes, "position", SettingsBindFlags.DEFAULT);

        var spinner = new Gtk.Spinner () {
            spinning = true,
            halign = CENTER,
            valign = CENTER,
            width_request = 32,
            height_request = 32
        };

        var first = new Granite.Placeholder (_("Keep Earlier Versions of Your Files")) {
            description = _("Get back files you deleted or changed. Snapshots stay on this disk, so they are not a backup.")
        };
        first.append_button (new ThemedIcon ("appointment-new"), _("Turn On Automatic Snapshots"),
                             _("Take them hourly, daily, weekly and when you sign in."))
            .clicked.connect (() => enable_defaults.begin ());
        first.append_button (new ThemedIcon ("document-new"), _("Take a Snapshot"),
                             _("Save your home folder as it is now."))
            .clicked.connect (() => activate_action ("take", null));

        stack = new Gtk.Stack () { vexpand = true, vhomogeneous = false, hhomogeneous = false };
        stack.add_named (spinner, "loading");
        stack.add_named (first, "first");
        stack.add_named (new Granite.Placeholder (_("Snapshots Are Not Available")) {
            description = _("Your home folder is not stored in a way that can be snapshotted. Snapshots work for accounts on encrypted disks; see System Settings → Disks."),
            icon = new ThemedIcon ("dialog-warning")
        }, "unsupported");
        stack.add_named (new Granite.Placeholder (_("Strata Can’t Start")) {
            description = _("If you haven’t allowed Strata on this account yet, open it in Software and choose Allow."),
            icon = new ThemedIcon ("dialog-warning")
        }, "unreachable");
        stack.add_named (panes, "main");

        rollback_bar = new Gtk.InfoBar () { message_type = WARNING, revealed = false };
        rollback_bar.add_child (new Gtk.Label (_("Your home folder rolls back when the computer restarts.")) {
            wrap = true,
            xalign = 0
        });
        rollback_bar.add_button (_("Cancel Rollback"), Gtk.ResponseType.CANCEL);
        rollback_bar.add_button (_("Restart Now"), Gtk.ResponseType.ACCEPT);
        rollback_bar.response.connect ((response) => {
            if (response == Gtk.ResponseType.ACCEPT) {
                confirm_restart ();
            } else if (response == Gtk.ResponseType.CANCEL) {
                cancel_rollback.begin ();
            }
        });

        toast = new Granite.Toast ("");
        var overlay = new Gtk.Overlay () { child = stack };
        overlay.add_overlay (toast);

        var root = new Gtk.Box (VERTICAL, 0);
        root.append (rollback_bar);
        root.append (overlay);
        child = root;

        set_default_size (settings.get_int ("window-width"), settings.get_int ("window-height"));
        maximized = settings.get_boolean ("window-maximized");
        close_request.connect (() => {
            settings.set_boolean ("window-maximized", maximized);
            if (!maximized) {
                settings.set_int ("window-width", get_width ());
                settings.set_int ("window-height", get_height ());
            }
            return false;
        });

        show_page ("loading");
        client.changed.connect (() => refresh.begin ());
        notify["is-active"].connect (() => {
            if (is_active && status != null) {
                refresh_if_new.begin ();
            }
        });
        refresh.begin ();
    }

    private delegate void Activated ();

    private SimpleAction action (string name, owned Activated activated) {
        var simple = new SimpleAction (name, null);
        simple.activate.connect (() => activated ());
        add_action (simple);
        return simple;
    }

    private void set_enabled (string name, bool enabled) {
        ((SimpleAction) lookup_action (name)).set_enabled (enabled);
    }

    private void add_actions () {
        action ("close", () => close ());
        action ("back", () => go_history (true));
        action ("forward", () => go_history (false));
        action ("up", () => {
            var slash = folder.last_index_of ("/");
            navigate (slash < 0 ? "" : folder.substring (0, slash));
        });
        action ("search", () => search_button.active = !search_button.active);
        action ("take", () => take_snapshot.begin ());
        action ("delete-snapshot", confirm_delete);
        action ("open-in-files", () => open_in_files.begin ());
        action ("rollback", confirm_rollback);
        action ("schedules", show_schedules);
        action ("open-item", () => {
            var entries = selected_entries ();
            if (entries.length == 1) {
                open_entry (entries[0]);
            }
        });
        action ("restore", () => restore.begin ());
        action ("history", show_history);
        action ("location", () => location_bar.edit ());
        add_action (settings.create_action ("changed-only"));
        settings.changed["changed-only"].connect (refilter);
        add_action (settings.create_action ("view-mode"));
        settings.changed["view-mode"].connect (() => {
            views.visible_child_name = settings.get_string ("view-mode");
            if (selected != null) {
                show_folder.begin ();
            }
        });
    }

    private Gtk.Button header_button (string icon, string action_name, string[] accels, string label) {
        return new Gtk.Button () {
            child = new Gtk.Image.from_icon_name (icon),
            action_name = action_name,
            tooltip_markup = Granite.markup_accel_tooltip (accels, label),
            has_frame = false,
            valign = CENTER
        };
    }

    private Gtk.ToggleButton view_button (string icon, string mode, string accel, string label) {
        return new Gtk.ToggleButton () {
            icon_name = icon,
            action_name = "win.view-mode",
            action_target = mode,
            tooltip_markup = Granite.markup_accel_tooltip ({ accel }, label)
        };
    }

    /* The same order as Files: back, forward, the views, then where you are */
    private void build_header () {
        location_bar = new LocationBar ();
        location_bar.navigate.connect (navigate);
        location_bar.typed.connect ((to) => go_to.begin (to));
        search_button = location_bar.search_button;

        var view_switcher = new Gtk.Box (HORIZONTAL, 0) { valign = CENTER, margin_start = 6, margin_end = 20 };
        view_switcher.add_css_class ("linked");
        view_switcher.append (view_button ("view-grid-symbolic", "grid", "<Control>1", _("View as Grid")));
        view_switcher.append (view_button ("view-list-symbolic", "list", "<Control>2", _("View as List")));
        view_switcher.append (view_button ("view-column-symbolic", "columns", "<Control>3", _("View in Columns")));

        restore_button = new Gtk.Button.with_label (_("Restore")) {
            action_name = "win.restore",
            valign = CENTER
        };
        restore_button.add_css_class (Granite.CssClass.SUGGESTED);

        var menu = new GLib.Menu ();
        var view_section = new GLib.Menu ();
        view_section.append (_("Show Only Changed Files"), "win.changed-only");
        menu.append_section (null, view_section);
        var snapshot_section = new GLib.Menu ();
        snapshot_section.append (_("Roll Back Home Folder…"), "win.rollback");
        snapshot_section.append (_("Delete Snapshot…"), "win.delete-snapshot");
        menu.append_section (null, snapshot_section);
        var settings_section = new GLib.Menu ();
        settings_section.append (_("Automatic Snapshots…"), "win.schedules");
        menu.append_section (null, settings_section);
        var menu_button = new Gtk.MenuButton () {
            child = new Gtk.Image.from_icon_name ("open-menu") { icon_size = LARGE },
            menu_model = menu,
            primary = true,
            has_frame = false,
            tooltip_text = _("Menu"),
            valign = CENTER
        };

        var back = header_button ("go-previous-symbolic", "win.back", { "<Alt>Left" }, _("Previous"));
        var forward = header_button ("go-next-symbolic", "win.forward", { "<Alt>Right" }, _("Next"));
        var open = header_button ("folder-open-symbolic", "win.open-in-files", {}, _("Open this snapshot in Files"));
        browsing = { back, forward, view_switcher, open, restore_button };

        header = new Gtk.HeaderBar ();
        header.pack_start (back);
        header.pack_start (forward);
        header.pack_start (view_switcher);
        header.pack_end (menu_button);
        header.pack_end (restore_button);
        header.pack_end (open);
        titlebar = header;
    }

    private Gtk.Widget build_sidebar () {
        snapshot_list = new Gtk.ListBox ();
        snapshot_list.add_css_class ("snapshot-list");
        snapshot_list.set_header_func (day_header);
        snapshot_list.row_selected.connect ((row) => {
            selected = row == null || status == null ? null : status.snapshots[row.get_index ()];
            show_snapshot.begin ();
        });

        var click = new Gtk.GestureClick () { button = Gdk.BUTTON_SECONDARY };
        click.pressed.connect ((n, x, y) => {
            var row = snapshot_list.get_row_at_y ((int) y);
            if (row != null) {
                snapshot_list.select_row (row);
                popup (snapshot_menu, snapshot_list, x, y);
            }
        });
        snapshot_list.add_controller (click);

        var menu = new GLib.Menu ();
        menu.append (_("Open in Files"), "win.open-in-files");
        menu.append (_("Roll Back Home Folder…"), "win.rollback");
        menu.append (_("Delete Snapshot…"), "win.delete-snapshot");
        snapshot_menu = context_menu (menu);

        free_label = new Gtk.Label ("") { xalign = 0, wrap = true };
        next_label = new Gtk.Label ("") { xalign = 0, wrap = true };
        var about = new Gtk.Box (VERTICAL, 2) { margin_top = 6, margin_bottom = 6, margin_start = 12, margin_end = 12 };
        about.append (free_label);
        about.append (next_label);
        about.add_css_class (Granite.CssClass.DIM);
        about.add_css_class ("caption");

        var take_content = new Gtk.Box (HORIZONTAL, 6);
        take_content.append (new Gtk.Image.from_icon_name ("list-add-symbolic"));
        take_content.append (new Gtk.Label (_("Take Snapshot")));
        var take = new Gtk.Button () {
            child = take_content,
            action_name = "win.take",
            has_frame = false,
            tooltip_markup = Granite.markup_accel_tooltip ({ "<Control>n" }, _("Take a snapshot now"))
        };
        var remove = new Gtk.Button.from_icon_name ("edit-delete-symbolic") {
            action_name = "win.delete-snapshot",
            has_frame = false,
            tooltip_text = _("Delete the selected snapshot")
        };
        var actions = new Gtk.ActionBar ();
        actions.pack_start (take);
        actions.pack_end (remove);

        var box = new Gtk.Box (VERTICAL, 0) { width_request = 200 };
        box.add_css_class ("sidebar");
        box.append (new Gtk.ScrolledWindow () { child = snapshot_list, hscrollbar_policy = NEVER, vexpand = true });
        box.append (about);
        box.append (actions);
        return box;
    }

    private Gtk.Widget build_files () {
        var name_factory = new Gtk.SignalListItemFactory ();
        name_factory.setup.connect ((object) => {
            var box = new Gtk.Box (HORIZONTAL, 12) { margin_start = 12, margin_end = 6 };
            box.append (new Gtk.Image () { pixel_size = 32 });
            box.append (new Gtk.Label ("") { xalign = 0, ellipsize = MIDDLE, hexpand = true });
            var cell = (Gtk.ListItem) object;
            cell.child = box;

            add_menu_click (box, cell);
        });
        name_factory.bind.connect ((object) => {
            var cell = (Gtk.ListItem) object;
            var entry = (Entry) cell.item;
            var box = (Gtk.Box) cell.child;
            ((Gtk.Image) box.get_first_child ()).gicon = entry.icon ();
            var label = (Gtk.Label) box.get_last_child ();
            label.label = entry.name;
            label.tooltip_text = entry.name;
        });

        var name_column = new Gtk.ColumnViewColumn (_("Name"), name_factory) {
            expand = true,
            resizable = true,
            sorter = new Gtk.CustomSorter ((a, b) => Entry.compare_names ((Entry) a, (Entry) b))
        };

        view = new Gtk.ColumnView (null) { enable_rubberband = true };
        view.add_css_class ("file-list");
        view.append_column (name_column);
        view.append_column (text_column (_("Size"), 100, 1,
            (entry) => entry.kind == "folder" ? "" : format_size (entry.size),
            (a, b) => a.size < b.size ? -1 : a.size > b.size ? 1 : Entry.compare_names (a, b)));
        view.append_column (text_column (_("Since Then"), 130, 0, (entry) => entry.change (),
            (a, b) => a.change ().collate (b.change ())));

        // Folders first whatever the column, as in Files
        var sorter = new Gtk.MultiSorter ();
        sorter.append (new Gtk.CustomSorter ((a, b) => {
            return (int) (((Entry) b).kind == "folder") - (int) (((Entry) a).kind == "folder");
        }));
        sorter.append (view.sorter);
        filter = new Gtk.CustomFilter ((object) => {
            var entry = (Entry) object;
            var query = search_entry.text.casefold ();
            return (!settings.get_boolean ("changed-only") || entry.status != "same")
                && (query == "" || entry.name.casefold ().contains (query));
        });
        selection = new Gtk.MultiSelection (new Gtk.SortListModel (new Gtk.FilterListModel (store, filter), sorter));
        view.model = selection;
        view.sort_by_column (name_column, ASCENDING);
        view.activate.connect ((position) => open_entry ((Entry) selection.get_item (position)));
        selection.selection_changed.connect (update_actions);

        var menu = new GLib.Menu ();
        menu.append (_("Open"), "win.open-item");
        menu.append (_("Restore"), "win.restore");
        menu.append (_("File History…"), "win.history");
        file_menu = context_menu (menu);

        search_entry = new Gtk.SearchEntry () { placeholder_text = _("Search this folder"), width_chars = 32 };
        search_bar = new Gtk.SearchBar () { child = search_entry };
        search_bar.connect_entry (search_entry);
        search_button.bind_property ("active", search_bar, "search-mode-enabled",
                                     BindingFlags.BIDIRECTIONAL | BindingFlags.SYNC_CREATE);
        search_entry.search_changed.connect (refilter);

        empty_label = new Gtk.Label ("") { valign = CENTER, halign = CENTER, can_target = false };
        empty_label.add_css_class (Granite.CssClass.DIM);
        var scroll = new Gtk.ScrolledWindow () { child = view };

        columns = new ColumnsView (client);
        columns.navigate.connect (navigate);
        columns.selection_changed.connect (update_actions);
        columns.menu_requested.connect ((from, x, y) => {
            update_actions ();
            popup (file_menu, from, x, y);
        });
        columns.failed.connect ((e) => fail (_("Could not read the snapshot"), e));
        var columns_scroll = new Gtk.ScrolledWindow () { child = columns, vscrollbar_policy = NEVER };
        // A newly opened column is scrolled into sight
        columns_scroll.hadjustment.changed.connect (() => {
            columns_scroll.hadjustment.value = columns_scroll.hadjustment.upper;
        });

        var list_overlay = new Gtk.Overlay () { child = scroll };
        var grid_overlay = new Gtk.Overlay () { child = build_grid () };
        views = new Gtk.Stack () { vexpand = true, hexpand = true };
        views.add_named (grid_overlay, "grid");
        views.add_named (list_overlay, "list");
        views.add_named (columns_scroll, "columns");
        views.add_css_class ("view");
        views.visible_child_name = settings.get_string ("view-mode");

        empty_label = new Gtk.Label ("") { valign = CENTER, halign = CENTER, can_target = false };
        empty_label.add_css_class (Granite.CssClass.DIM);
        var overlay = new Gtk.Overlay () { child = views };
        overlay.add_overlay (empty_label);

        var box = new Gtk.Box (VERTICAL, 0);
        box.append (search_bar);
        box.append (overlay);
        return box;
    }

    private Gtk.Widget build_grid () {
        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((object) => {
            var box = new Gtk.Box (VERTICAL, 3) { width_request = 96 };
            box.append (new Gtk.Image () { pixel_size = 64 });
            box.append (new Gtk.Label ("") {
                wrap = true,
                wrap_mode = Pango.WrapMode.WORD_CHAR,
                ellipsize = MIDDLE,
                lines = 2,
                max_width_chars = 14,
                justify = CENTER
            });
            var change = new Gtk.Label ("");
            change.add_css_class (Granite.CssClass.DIM);
            change.add_css_class ("caption");
            box.append (change);
            var cell = (Gtk.ListItem) object;
            cell.child = box;
            add_menu_click (box, cell);
        });
        factory.bind.connect ((object) => {
            var cell = (Gtk.ListItem) object;
            var entry = (Entry) cell.item;
            var image = (Gtk.Image) ((Gtk.Box) cell.child).get_first_child ();
            image.gicon = entry.icon ();
            var name = (Gtk.Label) image.get_next_sibling ();
            name.label = entry.name;
            name.tooltip_text = entry.name;
            ((Gtk.Label) name.get_next_sibling ()).label = entry.change ();
        });

        var grid = new Gtk.GridView (selection, factory) { max_columns = 100, enable_rubberband = true };
        grid.add_css_class ("file-grid");
        grid.activate.connect ((position) => open_entry ((Entry) selection.get_item (position)));
        return new Gtk.ScrolledWindow () { child = grid, hscrollbar_policy = NEVER };
    }

    private void add_menu_click (Gtk.Widget widget, Gtk.ListItem cell) {
        var click = new Gtk.GestureClick () { button = Gdk.BUTTON_SECONDARY };
        click.pressed.connect ((n, x, y) => {
            if (!selection.is_selected (cell.position)) {
                selection.select_item (cell.position, true);
            }
            popup (file_menu, widget, x, y);
        });
        widget.add_controller (click);
    }

    private void refilter () {
        columns.changed_only = settings.get_boolean ("changed-only");
        columns.query = search_entry.text.casefold ();
        columns.refilter ();
        filter.changed (DIFFERENT);
        update_empty ();
    }

    /* Menus hang off the window, not a list's row, which can go away under them */
    private Gtk.PopoverMenu context_menu (GLib.Menu model) {
        var menu = new Gtk.PopoverMenu.from_model (model) { has_arrow = false, halign = START };
        ((Gtk.Widget) this).realize.connect (() => {
            if (menu.get_parent () == null) {
                menu.set_parent (stack);
            }
        });
        return menu;
    }

    private void popup (Gtk.PopoverMenu menu, Gtk.Widget from, double x, double y) {
        Graphene.Point point;
        if (from.compute_point (stack, Graphene.Point () { x = (float) x, y = (float) y }, out point)) {
            menu.pointing_to = Gdk.Rectangle () { x = (int) point.x, y = (int) point.y, width = 1, height = 1 };
            menu.popup ();
        }
    }

    private delegate string CellText (Entry entry);

    private Gtk.ColumnViewColumn text_column (string title, int width, float xalign, owned CellText text,
                                              owned CompareDataFunc<Entry> compare) {
        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((object) => {
            ((Gtk.ListItem) object).child = new Gtk.Label ("") {
                xalign = xalign,
                ellipsize = END,
                margin_start = 6,
                margin_end = 6
            };
        });
        factory.bind.connect ((object) => {
            var cell = (Gtk.ListItem) object;
            ((Gtk.Label) cell.child).label = text ((Entry) cell.item);
        });
        return new Gtk.ColumnViewColumn (title, factory) {
            fixed_width = width,
            sorter = new Gtk.CustomSorter ((a, b) => compare ((Entry) a, (Entry) b)),
            resizable = true
        };
    }

    private void show_page (string name) {
        stack.visible_child_name = name;
        var main = name == "main";
        header.title_widget = main ? location_bar : null;
        if (!main) {
            search_button.active = false;
        }
        update_actions ();
    }

    private bool in_columns () {
        return settings.get_string ("view-mode") == "columns";
    }

    private GenericArray<Entry> selected_entries () {
        var entries = new GenericArray<Entry> ();
        var model = in_columns () ? columns.active_selection : (Gtk.SelectionModel) selection;
        for (uint i = 0; model != null && i < model.get_n_items (); i++) {
            if (model.is_selected (i)) {
                entries.add ((Entry) model.get_item (i));
            }
        }
        return entries;
    }

    private void update_actions () {
        var main = stack.visible_child_name == "main";
        var chosen = main && selected != null;
        var count = selected_entries ().length;

        set_enabled ("back", main && back_stack.length > 0);
        set_enabled ("forward", main && forward_stack.length > 0);
        set_enabled ("up", main && folder != "");
        set_enabled ("search", main);
        set_enabled ("location", main);
        set_enabled ("take", status != null && status.supported);
        set_enabled ("schedules", status != null && status.supported);
        set_enabled ("delete-snapshot", chosen);
        set_enabled ("open-in-files", chosen);
        set_enabled ("rollback", chosen);
        set_enabled ("open-item", chosen && count == 1);
        set_enabled ("restore", chosen && count > 0);
        set_enabled ("history", chosen && count == 1);
        foreach (unowned var widget in browsing) {
            widget.visible = main;
        }
        restore_button.label = count < 2 ? _("Restore")
            : ngettext ("Restore %u Item", "Restore %u Items", count).printf (count);
    }

    /* The folder the selection is in: in columns, not always the deepest one open */
    private string selection_folder () {
        return in_columns () ? columns.active_folder : folder;
    }

    private void open_entry (Entry entry) {
        if (entry.kind == "folder") {
            var from = selection_folder ();
            navigate (from == "" ? entry.name : from + "/" + entry.name);
        }
    }

    private async void go_to (string to) {
        try {
            yield client.list (selected.name, to);
        } catch (Error e) {
            fail (_("That folder is not in this snapshot"), e);
            return;
        }
        navigate (to);
    }

    private void navigate (string to) {
        if (to == folder) {
            return;
        }
        back_stack += folder;
        forward_stack = {};
        folder = to;
        show_folder.begin ();
    }

    private void go_history (bool back) {
        var length = back ? back_stack.length : forward_stack.length;
        if (length == 0) {
            return;
        }
        var to = back ? back_stack[length - 1] : forward_stack[length - 1];
        if (back) {
            back_stack = back_stack[0:length - 1];
            forward_stack += folder;
        } else {
            forward_stack = forward_stack[0:length - 1];
            back_stack += folder;
        }
        folder = to;
        show_folder.begin ();
    }

    /* Something the person did has worked */
    private void say (string text) {
        toast.title = text;
        toast.send_notification ();
    }

    private void fail (string heading, Error e) {
        var dialog = new Granite.MessageDialog.with_image_from_icon_name (
            heading, _("Nothing else was changed."), "dialog-error", Gtk.ButtonsType.CLOSE
        ) {
            transient_for = this,
            modal = true
        };
        dialog.show_error_details (e.message);
        dialog.response.connect (() => dialog.destroy ());
        dialog.present ();
    }

    private void confirm_restart () {
        confirm (_("Restart now?"), _("Save your work first. Your home folder rolls back as the computer starts."),
                 _("Restart Now"), () => restart.begin ());
    }

    private async void restart () {
        try {
            yield client.restart ();
        } catch (Error e) {
            fail (_("Could not restart"), e);
        }
    }

    private async void open_in_files () {
        try {
            yield client.browse (selected.name);
        } catch (Error e) {
            fail (_("Could not open the snapshot in Files"), e);
        }
    }

    private async void cancel_rollback () {
        try {
            yield client.cancel_rollback ();
        } catch (Error e) {
            fail (_("Could not cancel the rollback"), e);
        }
    }

    private static string day_of (DateTime time) {
        var now = new DateTime.now_local ();
        if (time.format ("%F") == now.format ("%F")) {
            return _("Today");
        }
        if (time.format ("%F") == now.add_days (-1).format ("%F")) {
            return _("Yesterday");
        }
        return time.format (Granite.DateTime.get_default_date_format (false, true, true));
    }

    private static string time_of (DateTime time) {
        return time.format (Granite.DateTime.get_default_time_format ());
    }

    private void day_header (Gtk.ListBoxRow row, Gtk.ListBoxRow? before) {
        var day = day_of (status.snapshots[row.get_index ()].time);
        if (before == null || day_of (status.snapshots[before.get_index ()].time) != day) {
            row.set_header (new Granite.HeaderLabel (day) { margin_start = 12, margin_end = 12, margin_top = 6 });
        } else {
            row.set_header (null);
        }
    }

    /* A scheduled snapshot is taken by another process, which tells nobody. Reloading only when the list differs
     * leaves what is selected alone. */
    private async void refresh_if_new () {
        try {
            var latest = yield client.status ();
            if (names (latest) != names (status)) {
                yield refresh ();
            }
        } catch (Error e) {
            debug ("Could not look for new snapshots: %s", e.message);
        }
    }

    private static string names (Status of) {
        var all = new StringBuilder ();
        foreach (unowned var snapshot in of.snapshots.data) {
            all.append (snapshot.name).append_c ('\n');
        }
        return all.str;
    }

    private async void refresh () {
        Status latest;
        try {
            latest = yield client.status ();
        } catch (Error e) {
            debug ("Could not reach Strata's service: %s", e.message);
            if (status == null) {
                show_page ("unreachable");
            } else {
                fail (_("Could not reach Strata’s service"), e);
            }
            return;
        }

        var keep_name = selected != null ? selected.name : null;
        selected = null;
        // A row's day is looked up by its position, so the rows go while the list they were made from is still here
        snapshot_list.remove_all ();
        status = latest;
        Gtk.ListBoxRow? again = null;
        foreach (unowned var snapshot in status.snapshots.data) {
            var text = new Gtk.Box (VERTICAL, 2);
            text.append (new Gtk.Label (time_of (snapshot.time)) { xalign = 0 });
            var kind = new Gtk.Label (snapshot.comment != "" ? snapshot.comment : Schedule.kind_title (snapshot.kind)) {
                xalign = 0,
                ellipsize = END
            };
            kind.add_css_class (Granite.CssClass.DIM);
            kind.add_css_class ("caption");
            text.append (kind);
            var box = new Gtk.Box (HORIZONTAL, 9) { margin_start = 12, margin_end = 12, margin_top = 3, margin_bottom = 3 };
            box.append (new Gtk.Image.from_icon_name ("document-open-recent") { pixel_size = 24 });
            box.append (text);
            var row = new Gtk.ListBoxRow () { child = box };
            snapshot_list.append (row);
            if (snapshot.name == keep_name || again == null) {
                again = row;
            }
        }

        rollback_bar.revealed = status.rollback != null;
        if (!status.supported) {
            show_page ("unsupported");
        } else if (status.snapshots.length == 0) {
            show_page ("first");
        } else {
            show_page ("main");
            snapshot_list.invalidate_headers ();
            snapshot_list.select_row (again);
        }
        yield update_about ();
    }

    private async void update_about () {
        free_label.label = _("%s free on this disk").printf (format_size (status.free));
        try {
            var next = yield client.next_run ();
            if (next == null) {
                next_label.label = _("Automatic snapshots are off");
            } else if (next.format ("%F") == new DateTime.now_local ().format ("%F")) {
                next_label.label = _("Next snapshot at %s").printf (time_of (next));
            } else {
                next_label.label = _("Next snapshot %s at %s").printf (day_of (next), time_of (next));
            }
        } catch (Error e) {
            debug ("No schedules: %s", e.message);
        }
    }

    private async void show_snapshot () {
        if (selected == null) {
            store.remove_all ();
            update_actions ();
            return;
        }
        title = "%s, %s — %s".printf (day_of (selected.time), time_of (selected.time), _("Strata"));
        // Another snapshot starts at the top; the same one, reloaded, stays where it was
        if (selected.name != shown) {
            shown = selected.name;
            folder = "";
            back_stack = {};
            forward_stack = {};
        }
        columns.clear ();
        yield show_folder ();
    }

    private async void show_folder () {
        store.remove_all ();
        search_entry.text = "";
        empty_label.label = "";
        location_bar.show_folder (folder);
        update_actions ();
        if (in_columns ()) {
            columns.open (selected.name, folder);
            return;
        }

        var wanted = selected.name + "\n" + folder;
        GenericArray<Entry> entries;
        try {
            entries = yield client.list (selected.name, folder);
        } catch (Error e) {
            fail (_("Could not read the snapshot"), e);
            return;
        }
        // Something else was opened while this was read
        if (selected == null || wanted != selected.name + "\n" + folder) {
            return;
        }
        store.remove_all ();
        foreach (unowned var entry in entries.data) {
            store.append (entry);
        }
        update_empty ();
        update_actions ();
    }

    private void update_empty () {
        if (in_columns ()) {
            empty_label.label = "";
        } else if (selection.get_n_items () > 0) {
            empty_label.label = "";
        } else if (store.get_n_items () == 0) {
            empty_label.label = _("This Folder Is Empty");
        } else if (search_entry.text != "") {
            empty_label.label = _("No Matching Files");
        } else {
            empty_label.label = _("Nothing Here Has Changed");
        }
    }

    private async void restore () {
        var snapshot = selected.name;
        var from = selection_folder ();
        var entries = selected_entries ();
        set_enabled ("restore", false);
        var kept = 0;
        try {
            foreach (unowned var entry in entries.data) {
                var path = from == "" ? entry.name : from + "/" + entry.name;
                if ((yield client.restore (snapshot, path)) != "") {
                    kept++;
                }
            }
        } catch (Error e) {
            fail (_("Could not restore"), e);
            update_actions ();
            return;
        }
        columns.clear ();
        yield show_folder ();
        say (kept == 0 ? _("Restored")
            : _("Restored. What was there before is kept beside it, marked “before restore”."));
    }

    private async void take_snapshot () {
        try {
            yield client.create ();
            say (_("Snapshot taken"));
        } catch (Error e) {
            fail (_("Could not take a snapshot"), e);
        }
    }

    private async void enable_defaults () {
        try {
            foreach (unowned var schedule in (yield client.schedules ()).data) {
                schedule.enabled = true;
                yield client.save_schedule (schedule);
            }
            yield client.create ();
        } catch (Error e) {
            fail (_("Could not turn on automatic snapshots"), e);
        }
    }

    private delegate void Confirmed ();

    private void confirm (string heading, string text, string action_label, owned Confirmed confirmed) {
        var dialog = new Granite.MessageDialog.with_image_from_icon_name (
            heading, text, "dialog-warning", Gtk.ButtonsType.CANCEL
        ) {
            transient_for = this,
            modal = true
        };
        dialog.add_button (action_label, Gtk.ResponseType.ACCEPT).add_css_class (Granite.CssClass.DESTRUCTIVE);
        dialog.response.connect ((response) => {
            if (response == Gtk.ResponseType.ACCEPT) {
                confirmed ();
            }
            dialog.destroy ();
        });
        dialog.present ();
    }

    private void confirm_delete () {
        var snapshot = selected.name;
        confirm (_("Delete this snapshot?"), _("The files as they were then can no longer be restored."),
                 _("Delete Snapshot"), () => remove_snapshot.begin (snapshot));
    }

    private async void remove_snapshot (string snapshot) {
        try {
            yield client.remove (snapshot);
            say (_("Snapshot deleted"));
        } catch (Error e) {
            fail (_("Could not delete the snapshot"), e);
        }
    }

    private void confirm_rollback () {
        var snapshot = selected.name;
        confirm (
            _("Roll back your home folder to %s, %s?").printf (day_of (selected.time), time_of (selected.time)),
            _("Files, app settings, passwords and keys return to that time. What you have now is saved first. This happens when the computer restarts."),
            _("Roll Back at Restart"), () => schedule_rollback.begin (snapshot)
        );
    }

    private async void schedule_rollback (string snapshot) {
        try {
            yield client.rollback (snapshot);
        } catch (Error e) {
            fail (_("Could not schedule the rollback"), e);
        }
    }

    private void show_history () {
        var entries = selected_entries ();
        if (entries.length != 1) {
            return;
        }
        var from = selection_folder ();
        var path = from == "" ? entries[0].name : from + "/" + entries[0].name;
        var dialog = new HistoryDialog (client, path, entries[0].name) { transient_for = this };
        dialog.close_request.connect (() => {
            // A version may have been restored
            columns.clear ();
            show_folder.begin ();
            return false;
        });
        dialog.present ();
    }

    private void show_schedules () {
        var dialog = new ScheduleDialog (client, status.keep) { transient_for = this };
        dialog.close_request.connect (() => {
            refresh.begin ();
            return false;
        });
        dialog.present ();
    }
}
