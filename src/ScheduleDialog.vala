/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* Which snapshots are taken by themselves, when, and how many of each are kept */
public class Strata.ScheduleDialog : Gtk.Window {
    public Client client { get; construct; }
    public Json.Object keep { get; construct; }

    private GenericArray<Schedule> schedules = new GenericArray<Schedule> ();
    private Gtk.Box rows;
    private Gtk.Stack pages;
    private Gtk.Box editor;
    private Gtk.Label problem;

    public ScheduleDialog (Client client, Json.Object keep) {
        Object (client: client, keep: keep);
    }

    construct {
        title = _("Automatic Snapshots");
        set_default_size (520, 420);

        rows = new Gtk.Box (VERTICAL, 12);
        var add = new Gtk.Button.with_label (_("Add Schedule")) { halign = START };
        add.clicked.connect (() => edit (null));

        var list = new Gtk.Box (VERTICAL, 12) { margin_top = 12, margin_bottom = 12, margin_start = 12, margin_end = 12 };
        list.append (rows);
        list.append (add);

        editor = new Gtk.Box (VERTICAL, 12) { margin_top = 12, margin_bottom = 12, margin_start = 12, margin_end = 12 };

        pages = new Gtk.Stack () { vexpand = true };
        pages.add_named (new Gtk.ScrolledWindow () { child = list }, "list");
        pages.add_named (new Gtk.ScrolledWindow () { child = editor }, "editor");

        problem = new Gtk.Label ("") { wrap = true, xalign = 0, margin_start = 12, margin_end = 12, margin_bottom = 6 };

        var box = new Gtk.Box (VERTICAL, 0);
        box.append (pages);
        box.append (problem);
        child = box;

        load.begin ();
    }

    private uint keep_of (string name) {
        return (uint) keep.get_int_member_with_default (name, 10);
    }

    private async void load () {
        try {
            schedules = yield client.schedules ();
        } catch (Error e) {
            problem.label = e.message;
            return;
        }

        Gtk.Widget? child;
        while ((child = rows.get_first_child ()) != null) {
            rows.remove (child);
        }
        foreach (unowned var schedule in schedules.data) {
            rows.append (row (schedule));
        }
    }

    private Gtk.Widget row (Schedule schedule) {
        var enabled = new Gtk.Switch () { active = schedule.enabled, valign = CENTER };
        enabled.update_property (Gtk.AccessibleProperty.LABEL, schedule.title (), -1);
        enabled.notify["active"].connect (() => {
            schedule.enabled = enabled.active;
            save.begin (schedule);
        });

        var text = new Gtk.Box (VERTICAL, 2) { hexpand = true };
        text.append (new Gtk.Label (schedule.title ()) { xalign = 0 });
        var summary = new Gtk.Label (schedule.summary ()) { xalign = 0, wrap = true };
        summary.add_css_class (Granite.CssClass.DIM);
        text.append (summary);

        var count = new Gtk.SpinButton.with_range (1, 1000, 1) { value = keep_of (schedule.name), valign = CENTER };
        count.update_property (Gtk.AccessibleProperty.LABEL, _("Snapshots to keep"), -1);
        count.value_changed.connect (() => retain.begin (schedule.name, (uint) count.value));

        var change = new Gtk.Button.from_icon_name ("document-edit-symbolic") {
            tooltip_text = _("Change times"),
            valign = CENTER
        };
        change.clicked.connect (() => edit (schedule));

        var box = new Gtk.Box (HORIZONTAL, 12);
        box.append (enabled);
        box.append (text);
        box.append (new Gtk.Label (_("Keep")));
        box.append (count);
        box.append (change);
        return box;
    }

    private async void save (Schedule schedule) {
        try {
            yield client.save_schedule (schedule);
            problem.label = "";
        } catch (Error e) {
            problem.label = e.message;
        }
    }

    private async void retain (string name, uint count) {
        keep.set_int_member (name, count);
        try {
            yield client.retain (name, count);
        } catch (Error e) {
            problem.label = e.message;
        }
    }

    private void edit (Schedule? existing) {
        Gtk.Widget? child;
        while ((child = editor.get_first_child ()) != null) {
            editor.remove (child);
        }
        problem.label = "";

        var name = new Gtk.Entry () {
            placeholder_text = _("Name, such as Work days"),
            text = existing != null ? existing.title () : "",
            sensitive = existing == null
        };
        editor.append (name);

        var times = new Gtk.Box (VERTICAL, 6);
        editor.append (times);
        if (existing != null) {
            foreach (unowned var time in existing.times.data) {
                times.append (time_row (times, time));
            }
        } else {
            times.append (time_row (times, new Time (TimeKind.DAILY, "12:00")));
        }

        var another = new Gtk.Button.with_label (_("Add Time")) { halign = START };
        another.clicked.connect (() => times.append (time_row (times, new Time (TimeKind.DAILY, "12:00"))));
        editor.append (another);

        var remove = new Gtk.Button.with_label (_("Remove Schedule")) {
            visible = existing != null,
            hexpand = true,
            halign = START
        };
        remove.add_css_class (Granite.CssClass.DESTRUCTIVE);
        remove.clicked.connect (() => remove_schedule.begin (existing.name));
        var cancel = new Gtk.Button.with_label (_("Cancel")) { halign = END, hexpand = existing == null };
        cancel.clicked.connect (() => {
            pages.visible_child_name = "list";
            problem.label = "";
        });
        var done = new Gtk.Button.with_label (_("Save")) { halign = END };
        done.add_css_class (Granite.CssClass.SUGGESTED);
        done.clicked.connect (() => {
            var schedule = new Schedule () {
                name = existing != null ? existing.name : Schedule.slug (name.text, schedules),
                enabled = existing != null ? existing.enabled : true
            };
            for (var row = times.get_first_child (); row != null; row = row.get_next_sibling ()) {
                var kind = (Gtk.DropDown) row.get_first_child ();
                var value = (Gtk.Entry) kind.get_next_sibling ();
                schedule.times.add (new Time ((TimeKind) kind.selected, value.text.strip ()));
            }
            finish.begin (schedule);
        });

        var buttons = new Gtk.Box (HORIZONTAL, 6);
        buttons.append (remove);
        buttons.append (cancel);
        buttons.append (done);
        editor.append (buttons);

        pages.visible_child_name = "editor";
    }

    private Gtk.Widget time_row (Gtk.Box times, Time time) {
        // In the order of TimeKind
        var kind = new Gtk.DropDown.from_strings ({
            _("Every hour"), _("Every day at"), _("Weekdays at"), _("Mondays at"), _("Calendar"), _("Cron"),
            _("After sign-in")
        }) { selected = time.kind };
        var value = new Gtk.Entry () { text = time.value, hexpand = true };

        kind.notify["selected"].connect (() => hint (kind, value));
        hint (kind, value);

        var remove = new Gtk.Button.from_icon_name ("edit-delete-symbolic") { tooltip_text = _("Remove this time") };
        var row = new Gtk.Box (HORIZONTAL, 6);
        row.append (kind);
        row.append (value);
        row.append (remove);
        remove.clicked.connect (() => times.remove (row));
        return row;
    }

    private void hint (Gtk.DropDown kind, Gtk.Entry value) {
        switch ((TimeKind) kind.selected) {
            case TimeKind.HOURLY:
                value.placeholder_text = "";
                value.text = "";
                break;
            case TimeKind.CALENDAR:
                value.placeholder_text = "Sat *-*-1..7 18:00";
                break;
            case TimeKind.CRON:
                value.placeholder_text = "30 9 * * 1-5";
                break;
            case TimeKind.AFTER_SIGN_IN:
                value.placeholder_text = "5min";
                break;
            default:
                value.placeholder_text = "12:00";
                break;
        }
        value.sensitive = kind.selected != TimeKind.HOURLY;
    }

    private async void finish (Schedule schedule) {
        try {
            // The computer checks every expression and says what is wrong with it
            yield client.save_schedule (schedule);
        } catch (Error e) {
            problem.label = e.message;
            return;
        }
        pages.visible_child_name = "list";
        problem.label = "";
        yield load ();
    }

    private async void remove_schedule (string name) {
        try {
            yield client.remove_schedule (name);
        } catch (Error e) {
            problem.label = e.message;
            return;
        }
        pages.visible_child_name = "list";
        yield load ();
    }
}
