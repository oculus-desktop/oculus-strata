/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* Snapshots on the left, the files of the chosen one on the right */
public class Strata.MainWindow : Gtk.ApplicationWindow {
    public Client client { get; construct; }

    private Status? status;
    private Gtk.Button take;
    private Snapshot? selected;
    private string folder = "";
    private GenericSet<string> checked = new GenericSet<string> (str_hash, str_equal);

    private Gtk.Stack stack;
    private Gtk.ListBox snapshot_list;
    private Gtk.ListBox file_list;
    private Gtk.Label title_label;
    private Gtk.Label kind_label;
    private Gtk.Label path_label;
    private Gtk.Button up_button;
    private Gtk.CheckButton changed_only;
    private Gtk.Button restore_button;
    private Gtk.Label footer;
    private Gtk.Label message;
    private Gtk.Revealer message_revealer;
    private Gtk.Revealer rollback_revealer;

    public MainWindow (Gtk.Application application, Client client) {
        Object (application: application, client: client);
    }

    construct {
        title = _("Strata");
        set_default_size (900, 600);

        // Off until the service says this home can be snapshotted
        take = new Gtk.Button.with_label (_("Take Snapshot")) { sensitive = false };
        take.clicked.connect (() => take_snapshot.begin ());

        var schedule_button = new Gtk.Button.from_icon_name ("open-menu-symbolic") {
            tooltip_text = _("Automatic snapshots")
        };
        schedule_button.clicked.connect (show_schedules);

        var header = new Gtk.HeaderBar ();
        header.pack_end (schedule_button);
        header.pack_end (take);
        titlebar = header;

        snapshot_list = new Gtk.ListBox ();
        snapshot_list.set_header_func (day_header);
        snapshot_list.row_selected.connect ((row) => {
            selected = row == null || status == null ? null : status.snapshots[row.get_index ()];
            folder = "";
            show_snapshot.begin ();
        });
        var sidebar = new Gtk.ScrolledWindow () {
            child = snapshot_list,
            hscrollbar_policy = NEVER,
            width_request = 220
        };
        sidebar.add_css_class ("sidebar");

        title_label = new Gtk.Label ("") {
            xalign = 0,
            hexpand = true
        };
        title_label.add_css_class ("title-3");
        kind_label = new Gtk.Label ("") {
            xalign = 1,
            wrap = true
        };

        var browse = new Gtk.Button.with_label (_("Browse in Files"));
        browse.clicked.connect (() => open_in_files.begin ());
        var rollback = new Gtk.Button.with_label (_("Roll Back Home…"));
        rollback.clicked.connect (confirm_rollback);
        var delete_button = new Gtk.Button.from_icon_name ("edit-delete-symbolic") {
            tooltip_text = _("Delete this snapshot"),
            halign = END,
            hexpand = true
        };
        delete_button.clicked.connect (confirm_delete);

        var title_box = new Gtk.Box (HORIZONTAL, 12);
        title_box.append (title_label);
        title_box.append (kind_label);
        var actions = new Gtk.Box (HORIZONTAL, 6);
        actions.append (browse);
        actions.append (rollback);
        actions.append (delete_button);

        up_button = new Gtk.Button.from_icon_name ("go-up-symbolic") {
            tooltip_text = _("Parent folder")
        };
        up_button.clicked.connect (() => {
            var slash = folder.last_index_of ("/");
            folder = slash < 0 ? "" : folder.substring (0, slash);
            show_folder.begin ();
        });
        path_label = new Gtk.Label ("") {
            xalign = 0,
            hexpand = true,
            ellipsize = START
        };
        changed_only = new Gtk.CheckButton.with_label (_("Only what changed"));
        changed_only.toggled.connect (() => file_list.invalidate_filter ());

        var path_box = new Gtk.Box (HORIZONTAL, 6);
        path_box.append (up_button);
        path_box.append (path_label);
        path_box.append (changed_only);

        file_list = new Gtk.ListBox () {
            selection_mode = NONE,
            activate_on_single_click = true
        };
        file_list.set_filter_func ((row) => !changed_only.active || row.get_data<bool> ("changed"));
        file_list.set_placeholder (new Gtk.Label (_("Nothing to show here")) { margin_top = 24 });
        file_list.row_activated.connect ((row) => {
            unowned var entry = row.get_data<Entry> ("entry");
            if (entry.kind == "folder") {
                folder = folder == "" ? entry.name : folder + "/" + entry.name;
                show_folder.begin ();
            }
        });

        restore_button = new Gtk.Button () {
            halign = END,
            sensitive = false
        };
        restore_button.add_css_class (Granite.CssClass.SUGGESTED);
        restore_button.clicked.connect (() => restore.begin ());

        var content = new Gtk.Box (VERTICAL, 12) {
            margin_top = 12,
            margin_bottom = 12,
            margin_start = 12,
            margin_end = 12,
            hexpand = true
        };
        content.append (title_box);
        content.append (actions);
        content.append (new Gtk.Separator (HORIZONTAL));
        content.append (path_box);
        content.append (new Gtk.ScrolledWindow () { child = file_list, vexpand = true });
        content.append (restore_button);

        var panes = new Gtk.Paned (HORIZONTAL) {
            start_child = sidebar,
            end_child = content,
            shrink_start_child = false,
            shrink_end_child = false,
            position = 240,
            vexpand = true
        };

        var loading = new Gtk.Spinner () {
            spinning = true,
            halign = CENTER,
            valign = CENTER
        };

        var turn_on = new Gtk.Button.with_label (_("Turn On Automatic Snapshots"));
        turn_on.add_css_class (Granite.CssClass.SUGGESTED);
        turn_on.clicked.connect (() => enable_defaults.begin ());
        var take_one = new Gtk.Button.with_label (_("Take One Now"));
        take_one.clicked.connect (() => take_snapshot.begin ());
        var first_buttons = new Gtk.Box (HORIZONTAL, 12) { halign = CENTER };
        first_buttons.append (turn_on);
        first_buttons.append (take_one);

        stack = new Gtk.Stack () { vexpand = true };
        stack.add_named (loading, "loading");
        stack.add_named (page ("com.oculusdesktop.strata", _("Keep earlier versions of your files"),
                               _("Get back files you deleted or changed."), first_buttons), "first");
        stack.add_named (page ("dialog-warning", _("Snapshots are not available"),
                               _("Your home folder is not stored in a way that can be snapshotted. This works for accounts on encrypted disks; see Settings, Disks."), null), "unsupported");
        stack.add_named (page ("dialog-warning", _("Strata can't start"),
                               _("If you haven't allowed Strata on this account yet, open it in Software and choose Allow."), null), "unreachable");
        stack.add_named (panes, "main");

        var cancel = new Gtk.Button.with_label (_("Cancel Rollback"));
        cancel.clicked.connect (() => cancel_rollback.begin ());
        var rollback_bar = new Gtk.Box (HORIZONTAL, 12) {
            margin_top = 6,
            margin_bottom = 6,
            margin_start = 12,
            margin_end = 12
        };
        rollback_bar.append (new Gtk.Label (_("Your home folder rolls back when the computer restarts.")) {
            hexpand = true,
            xalign = 0,
            wrap = true
        });
        rollback_bar.append (cancel);
        var restart_now = new Gtk.Button.with_label (_("Restart Now"));
        restart_now.add_css_class (Granite.CssClass.SUGGESTED);
        restart_now.clicked.connect (confirm_restart);
        rollback_bar.append (restart_now);
        rollback_revealer = new Gtk.Revealer () { child = rollback_bar };

        message = new Gtk.Label ("") {
            wrap = true,
            xalign = 0,
            selectable = true,
            margin_top = 6,
            margin_bottom = 6,
            margin_start = 12,
            margin_end = 12
        };
        message_revealer = new Gtk.Revealer () { child = message };

        footer = new Gtk.Label ("") {
            xalign = 0,
            ellipsize = END,
            margin_top = 6,
            margin_bottom = 6,
            margin_start = 12,
            margin_end = 12
        };
        footer.add_css_class (Granite.CssClass.DIM);

        var root = new Gtk.Box (VERTICAL, 0);
        root.append (rollback_revealer);
        root.append (stack);
        root.append (message_revealer);
        root.append (new Gtk.Separator (HORIZONTAL));
        root.append (footer);
        child = root;

        client.changed.connect (() => refresh.begin ());
        notify["is-active"].connect (() => {
            if (is_active && status != null) {
                refresh_if_new.begin ();
            }
        });
        refresh.begin ();
    }

    private Gtk.Widget page (string icon, string heading, string text, Gtk.Widget? extra) {
        var box = new Gtk.Box (VERTICAL, 12) {
            halign = CENTER,
            valign = CENTER,
            margin_start = 24,
            margin_end = 24
        };
        box.append (new Gtk.Image.from_icon_name (icon) { pixel_size = 96 });
        var head = new Gtk.Label (heading) { wrap = true, justify = CENTER };
        head.add_css_class ("title-2");
        box.append (head);
        box.append (new Gtk.Label (text) { wrap = true, justify = CENTER, max_width_chars = 50 });
        if (extra != null) {
            box.append (extra);
        }
        return box;
    }

    private void say (string text) {
        message.label = text;
        message_revealer.reveal_child = text != "";
    }

    private void confirm_restart () {
        confirm (_("Restart now?"), _("Save your work first. Your home folder rolls back as the computer starts."),
                 _("Restart Now"), "dialog-warning", () => restart.begin ());
    }

    private async void restart () {
        try {
            yield client.restart ();
        } catch (Error e) {
            say (e.message);
        }
    }

    private async void open_in_files () {
        try {
            yield client.browse (selected.name);
        } catch (Error e) {
            say (e.message);
        }
    }

    private async void cancel_rollback () {
        try {
            yield client.cancel_rollback ();
            say ("");
        } catch (Error e) {
            say (e.message);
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
        return time.format ("%e %B %Y").strip ();
    }

    private void day_header (Gtk.ListBoxRow row, Gtk.ListBoxRow? before) {
        var day = day_of (status.snapshots[row.get_index ()].time);
        if (before == null || day_of (status.snapshots[before.get_index ()].time) != day) {
            var label = new Gtk.Label (day) {
                xalign = 0,
                margin_top = 12,
                margin_start = 12,
                margin_bottom = 3
            };
            label.add_css_class ("heading");
            row.set_header (label);
        } else {
            row.set_header (null);
        }
    }

    /* A scheduled snapshot is taken by another process, which tells nobody. Reloading only when the list differs
     * leaves what is ticked alone. */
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
        if (status == null) {
            stack.visible_child_name = "loading";
        }
        try {
            status = yield client.status ();
        } catch (Error e) {
            debug ("Could not reach Strata's service: %s", e.message);
            if (status == null) {
                stack.visible_child_name = "unreachable";
            } else {
                say (_("Could not reach Strata's service: %s").printf (e.message));
            }
            return;
        }

        take.sensitive = status.supported;

        var keep_name = selected != null ? selected.name : null;
        selected = null;
        snapshot_list.remove_all ();
        Gtk.ListBoxRow? again = null;
        foreach (unowned var snapshot in status.snapshots.data) {
            var box = new Gtk.Box (VERTICAL, 2) { margin_start = 12, margin_top = 6, margin_bottom = 6 };
            box.append (new Gtk.Label (snapshot.time.format ("%H:%M") + "  " + Schedule.kind_title (snapshot.kind)) {
                xalign = 0
            });
            if (snapshot.comment != "") {
                var comment = new Gtk.Label (snapshot.comment) { xalign = 0, ellipsize = END };
                comment.add_css_class (Granite.CssClass.DIM);
                box.append (comment);
            }
            var row = new Gtk.ListBoxRow () { child = box };
            snapshot_list.append (row);
            if (snapshot.name == keep_name || again == null) {
                again = row;
            }
        }

        if (!status.supported) {
            stack.visible_child_name = "unsupported";
        } else if (status.snapshots.length == 0) {
            stack.visible_child_name = "first";
        } else {
            stack.visible_child_name = "main";
            snapshot_list.invalidate_headers ();
            snapshot_list.select_row (again);
        }
        rollback_revealer.reveal_child = status.rollback != null;
        yield update_footer ();
    }

    private async void update_footer () {
        string[] parts = { _("%s free").printf (format_size (status.free)) };
        try {
            var next = yield client.next_run ();
            if (next != null) {
                var at = next.format ("%H:%M");
                var today = next.format ("%F") == new DateTime.now_local ().format ("%F");
                parts += today ? _("Next snapshot at %s").printf (at)
                    : _("Next snapshot %s at %s").printf (next.format ("%e %B").strip (), at);
            } else {
                parts += _("Automatic snapshots are off");
            }
        } catch (Error e) {
            debug ("No schedules: %s", e.message);
        }
        parts += _("Snapshots are not a backup");
        footer.label = string.joinv (" · ", parts);
    }

    private async void show_snapshot () {
        if (selected == null) {
            return;
        }
        title_label.label = "%s, %s".printf (day_of (selected.time), selected.time.format ("%H:%M"));
        kind_label.label = Schedule.kind_title (selected.kind);
        yield show_folder ();
    }

    private async void show_folder () {
        checked.remove_all ();
        update_restore_button ();
        path_label.label = folder == "" ? _("Home") : _("Home") + " › " + folder.replace ("/", " › ");
        up_button.sensitive = folder != "";
        file_list.remove_all ();

        var wanted = selected.name + "\n" + folder;
        GenericArray<Entry> entries;
        try {
            entries = yield client.list (selected.name, folder);
        } catch (Error e) {
            say (e.message);
            return;
        }
        // Something else was opened while this was read
        if (selected == null || wanted != selected.name + "\n" + folder) {
            return;
        }
        say ("");
        file_list.remove_all ();
        foreach (unowned var entry in entries.data) {
            file_list.append (file_row (entry));
        }
    }

    private Gtk.ListBoxRow file_row (Entry entry) {
        var check = new Gtk.CheckButton () { valign = CENTER };
        check.update_property (Gtk.AccessibleProperty.LABEL, entry.name, -1);
        check.toggled.connect (() => {
            var path = folder == "" ? entry.name : folder + "/" + entry.name;
            if (check.active) {
                checked.add (path);
            } else {
                checked.remove (path);
            }
            update_restore_button ();
        });

        var is_folder = entry.kind == "folder";
        var box = new Gtk.Box (HORIZONTAL, 9) { margin_top = 6, margin_bottom = 6, margin_start = 6, margin_end = 6 };
        box.append (check);
        box.append (new Gtk.Image.from_icon_name (is_folder ? "folder" : "text-x-generic"));
        box.append (new Gtk.Label (entry.name) { xalign = 0, hexpand = true, ellipsize = MIDDLE });
        if (entry.status != "same") {
            box.append (new Gtk.Label (entry.status == "deleted" ? _("Deleted") : _("Changed")));
        }
        var size = new Gtk.Label (is_folder ? "" : format_size (entry.size)) { width_chars = 9, xalign = 1 };
        size.add_css_class (Granite.CssClass.DIM);
        box.append (size);

        var row = new Gtk.ListBoxRow () { child = box };
        row.set_data<Entry> ("entry", entry);
        row.set_data<bool> ("changed", entry.status != "same");
        return row;
    }

    private void update_restore_button () {
        var count = checked.length;
        restore_button.sensitive = count > 0;
        restore_button.label = count == 0 ? _("Restore")
            : ngettext ("Restore %u Item", "Restore %u Items", count).printf (count);
    }

    private async void restore () {
        var snapshot = selected.name;
        var paths = new GenericArray<string> ();
        checked.foreach ((path) => paths.add (path));
        restore_button.sensitive = false;
        var kept = 0;
        try {
            foreach (unowned var path in paths.data) {
                if ((yield client.restore (snapshot, path)) != "") {
                    kept++;
                }
            }
        } catch (Error e) {
            say (e.message);
            return;
        }
        yield show_folder ();
        say (kept == 0 ? _("Restored.")
            : _("Restored. What was there before is kept beside it, marked “before restore”."));
    }

    private async void take_snapshot () {
        try {
            yield client.create ();
            say ("");
        } catch (Error e) {
            say (e.message);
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
            say (e.message);
        }
    }

    private void confirm (string heading, string text, string action, string icon, owned Confirmed confirmed) {
        var dialog = new Granite.MessageDialog.with_image_from_icon_name (heading, text, icon, Gtk.ButtonsType.CANCEL) {
            transient_for = this,
            modal = true
        };
        dialog.add_button (action, Gtk.ResponseType.ACCEPT).add_css_class (Granite.CssClass.DESTRUCTIVE);
        dialog.response.connect ((response) => {
            if (response == Gtk.ResponseType.ACCEPT) {
                confirmed ();
            }
            dialog.destroy ();
        });
        dialog.present ();
    }

    private delegate void Confirmed ();

    private void confirm_delete () {
        var snapshot = selected.name;
        confirm (_("Delete this snapshot?"), _("The files as they were then can no longer be restored."),
                 _("Delete"), "dialog-warning", () => remove_snapshot.begin (snapshot));
    }

    private async void remove_snapshot (string snapshot) {
        try {
            yield client.remove (snapshot);
            say ("");
        } catch (Error e) {
            say (e.message);
        }
    }

    private void confirm_rollback () {
        var snapshot = selected.name;
        confirm (
            _("Roll back your home folder to %s?").printf (title_label.label),
            _("Files, app settings, passwords and keys return to that time. What you have now is saved first. This happens when the computer restarts."),
            _("Roll Back at Restart"), "dialog-warning", () => schedule_rollback.begin (snapshot)
        );
    }

    private async void schedule_rollback (string snapshot) {
        try {
            yield client.rollback (snapshot);
            say ("");
        } catch (Error e) {
            say (e.message);
        }
    }

    public void show_schedules () {
        if (status == null) {
            return;
        }
        var dialog = new ScheduleDialog (client, status.keep) {
            transient_for = this,
            modal = true
        };
        dialog.close_request.connect (() => {
            refresh.begin ();
            return false;
        });
        dialog.present ();
    }
}
