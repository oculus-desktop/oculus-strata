/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* Files' location bar: the folders to here as breadcrumbs, which turn into a path to type when clicked beside them */
public class Strata.LocationBar : Gtk.Box {
    private Gtk.Stack stack;
    private Gtk.Box crumbs;
    private Gtk.Entry entry;
    private string folder = "";

    public Gtk.ToggleButton search_button { get; private set; }

    /* A crumb was clicked */
    public signal void navigate (string folder);
    /* A path was typed, which may not exist */
    public signal void typed (string folder);

    construct {
        hexpand = true;
        valign = CENTER;
        add_css_class ("location-bar");

        crumbs = new Gtk.Box (HORIZONTAL, 0) { halign = START };
        var scroll = new Gtk.ScrolledWindow () {
            child = crumbs,
            vscrollbar_policy = NEVER,
            hscrollbar_policy = EXTERNAL,
            margin_start = 4,
            margin_end = 32
        };
        var click = new Gtk.GestureClick ();
        click.released.connect ((n, x, y) => {
            var hit = scroll.pick (x, y, DEFAULT);
            if (hit == null || hit.get_ancestor (typeof (Gtk.Button)) == null) {
                edit ();
            }
        });
        scroll.add_controller (click);

        // A large natural width, so that the bar takes all the room the header has, as in Files
        var frame = new Gtk.Entry () { can_focus = false, can_target = false, max_width_chars = 1000 };
        search_button = new Gtk.ToggleButton () {
            icon_name = "edit-find-symbolic",
            tooltip_markup = Granite.markup_accel_tooltip ({ "<Control>f" }, _("Search this folder")),
            halign = END,
            valign = CENTER
        };
        var shown = new Gtk.Overlay () { child = frame };
        shown.add_overlay (scroll);
        shown.add_overlay (search_button);

        entry = new Gtk.Entry () { max_width_chars = 1000, secondary_icon_name = "go-jump-symbolic" };
        entry.activate.connect (go);
        entry.icon_press.connect (go);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((key) => {
            if (key == Gdk.Key.Escape) {
                stack.visible_child_name = "crumbs";
                return true;
            }
            return false;
        });
        entry.add_controller (keys);
        var focus = new Gtk.EventControllerFocus ();
        focus.leave.connect (() => stack.visible_child_name = "crumbs");
        entry.add_controller (focus);

        stack = new Gtk.Stack () { hexpand = true };
        stack.add_named (shown, "crumbs");
        stack.add_named (entry, "entry");
        append (stack);
        show_folder ("");
    }

    public void edit () {
        entry.text = "~/" + folder;
        stack.visible_child_name = "entry";
        entry.grab_focus ();
    }

    private void go () {
        var text = entry.text.strip ();
        if (text.has_prefix ("~")) {
            text = text.substring (1);
        }
        string[] parts = {};
        foreach (unowned var part in text.split ("/")) {
            if (part != "") {
                parts += part;
            }
        }
        stack.visible_child_name = "crumbs";
        typed (string.joinv ("/", parts));
    }

    public void show_folder (string to) {
        folder = to;
        stack.visible_child_name = "crumbs";
        Gtk.Widget? child;
        while ((child = crumbs.get_first_child ()) != null) {
            crumbs.remove (child);
        }

        var home = new Gtk.Box (HORIZONTAL, 6);
        home.append (new Gtk.Image.from_icon_name ("go-home-symbolic"));
        home.append (new Gtk.Label (_("Home")));
        add_crumb (home, "");
        var so_far = "";
        foreach (unowned var part in folder.split ("/")) {
            if (part == "") {
                continue;
            }
            so_far = so_far == "" ? part : so_far + "/" + part;
            crumbs.append (chevron ());
            add_crumb (new Gtk.Label (part), so_far);
        }
    }

    private void add_crumb (Gtk.Widget content, string path) {
        var button = new Gtk.Button () { child = content };
        button.clicked.connect (() => navigate (path));
        crumbs.append (button);
    }

    /* The angled line between breadcrumbs, the full height of the bar */
    private static Gtk.Widget chevron () {
        var area = new Gtk.DrawingArea () { content_width = 10, content_height = 24 };
        area.set_draw_func ((widget, cr, width, height) => {
            var color = widget.get_color ();
            cr.set_source_rgba (color.red, color.green, color.blue, 0.3);
            cr.set_line_width (1);
            cr.move_to (2, 2);
            cr.line_to (width - 2, height / 2.0);
            cr.line_to (2, height - 2);
            cr.stroke ();
        });
        return area;
    }
}
