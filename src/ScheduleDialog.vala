/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* Which snapshots are taken by themselves, when, and how many of each are kept */
public class Strata.ScheduleDialog : Granite.Dialog {
    public Client client { get; construct; }
    public Json.Object keep { get; construct; }

    private GenericArray<Schedule> schedules = new GenericArray<Schedule> ();
    private Gtk.ListBox rows;
    private Gtk.Label problem;

    public ScheduleDialog (Client client, Json.Object keep) {
        Object (client: client, keep: keep);
    }

    construct {
        title = _("Automatic Snapshots");
        set_default_size (540, 440);

        rows = new Gtk.ListBox () { selection_mode = NONE, show_separators = true };
        rows.add_css_class (Granite.CssClass.CARD);

        problem = new Gtk.Label ("") { wrap = true, xalign = 0 };
        problem.add_css_class (Granite.CssClass.ERROR);

        var box = new Gtk.Box (VERTICAL, 6) { margin_start = 12, margin_end = 12 };
        box.append (new Granite.HeaderLabel (_("Automatic Snapshots")));
        box.append (new Gtk.ScrolledWindow () { child = rows, hscrollbar_policy = NEVER, vexpand = true });
        box.append (problem);
        get_content_area ().append (box);

        var add = (Gtk.Button) add_button (_("Add Schedule…"), Gtk.ResponseType.APPLY);
        add.clicked.connect (() => edit (null));
        add_button (_("Close"), Gtk.ResponseType.CLOSE);
        response.connect ((id) => {
            if (id == Gtk.ResponseType.CLOSE) {
                close ();
            }
        });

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

        rows.remove_all ();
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
        summary.add_css_class ("caption");
        text.append (summary);

        var count = new Gtk.SpinButton.with_range (1, 1000, 1) { value = keep_of (schedule.name), valign = CENTER };
        count.update_property (Gtk.AccessibleProperty.LABEL, _("Snapshots to keep"), -1);
        count.value_changed.connect (() => retain.begin (schedule.name, (uint) count.value));

        var change = new Gtk.Button.from_icon_name ("document-edit-symbolic") {
            tooltip_text = _("Change times"),
            has_frame = false,
            valign = CENTER
        };
        change.clicked.connect (() => edit (schedule));

        var box = new Gtk.Box (HORIZONTAL, 12) { margin_top = 6, margin_bottom = 6, margin_start = 12, margin_end = 6 };
        box.append (text);
        box.append (new Gtk.Label (_("Keep")));
        box.append (count);
        box.append (change);
        box.append (enabled);
        return new Gtk.ListBoxRow () { child = box, activatable = false };
    }

    private async void save (Schedule schedule) {
        try {
            yield client.save_schedule (schedule);
            problem.label = "";
        } catch (Error e) {
            problem.label = e.message;
            // The switch shows what really is
            load.begin ();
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
        var editor = new ScheduleEditor (client, schedules, existing) { transient_for = this, modal = true };
        editor.saved.connect (() => load.begin ());
        editor.present ();
    }
}

/* One schedule's name and times. Nothing changes until Save. */
public class Strata.ScheduleEditor : Granite.Dialog {
    public Client client { get; construct; }
    public GenericArray<Schedule> schedules { get; construct; }
    public Schedule? existing { get; construct; }

    public signal void saved ();

    private Gtk.Entry name_entry;
    private Gtk.Box times;
    private Gtk.Label problem;

    public ScheduleEditor (Client client, GenericArray<Schedule> schedules, Schedule? existing) {
        Object (client: client, schedules: schedules, existing: existing);
    }

    construct {
        title = existing != null ? _("Edit Schedule") : _("Add Schedule");
        set_default_size (460, -1);

        name_entry = new Gtk.Entry () {
            placeholder_text = _("Such as Work days"),
            text = existing != null ? existing.title () : "",
            sensitive = existing == null
        };

        times = new Gtk.Box (VERTICAL, 6);
        if (existing != null) {
            foreach (unowned var time in existing.times.data) {
                times.append (time_row (time));
            }
        } else {
            times.append (time_row (new Time (TimeKind.DAILY, "12:00")));
        }

        var another = new Gtk.Button.with_label (_("Add Time")) { halign = START };
        another.clicked.connect (() => times.append (time_row (new Time (TimeKind.DAILY, "12:00"))));

        problem = new Gtk.Label ("") { wrap = true, xalign = 0, max_width_chars = 40 };
        problem.add_css_class (Granite.CssClass.ERROR);

        var box = new Gtk.Box (VERTICAL, 6) { margin_start = 12, margin_end = 12 };
        box.append (new Granite.HeaderLabel (_("Name")));
        box.append (name_entry);
        box.append (new Granite.HeaderLabel (_("Times")));
        box.append (times);
        box.append (another);
        box.append (problem);
        get_content_area ().append (box);

        if (existing != null) {
            add_button (_("Remove Schedule"), Gtk.ResponseType.REJECT).add_css_class (Granite.CssClass.DESTRUCTIVE);
        }
        add_button (_("Cancel"), Gtk.ResponseType.CANCEL);
        add_button (_("Save"), Gtk.ResponseType.ACCEPT).add_css_class (Granite.CssClass.SUGGESTED);
        set_default_response (Gtk.ResponseType.ACCEPT);
        response.connect ((id) => {
            if (id == Gtk.ResponseType.ACCEPT) {
                finish.begin ();
            } else if (id == Gtk.ResponseType.REJECT) {
                remove_schedule.begin ();
            } else if (id == Gtk.ResponseType.CANCEL) {
                close ();
            }
        });
    }

    private Gtk.Widget time_row (Time time) {
        // In the order of TimeKind
        var kind = new Gtk.DropDown.from_strings ({
            _("Every hour"), _("Every day at"), _("Weekdays at"), _("Mondays at"), _("Calendar"), _("Cron"),
            _("After sign-in")
        }) { selected = time.kind };
        var value = new Gtk.Entry () { text = time.value, hexpand = true };

        kind.notify["selected"].connect (() => hint (kind, value));
        hint (kind, value);

        var remove = new Gtk.Button.from_icon_name ("edit-delete-symbolic") {
            tooltip_text = _("Remove this time"),
            has_frame = false
        };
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

    private async void finish () {
        var schedule = new Schedule () {
            name = existing != null ? existing.name : Schedule.slug (name_entry.text, schedules),
            enabled = existing != null ? existing.enabled : true
        };
        for (var row = times.get_first_child (); row != null; row = row.get_next_sibling ()) {
            var kind = (Gtk.DropDown) row.get_first_child ();
            var value = (Gtk.Entry) kind.get_next_sibling ();
            schedule.times.add (new Time ((TimeKind) kind.selected, value.text.strip ()));
        }
        try {
            // The computer checks every expression and says what is wrong with it
            yield client.save_schedule (schedule);
        } catch (Error e) {
            problem.label = e.message;
            return;
        }
        saved ();
        close ();
    }

    private async void remove_schedule () {
        try {
            yield client.remove_schedule (existing.name);
        } catch (Error e) {
            problem.label = e.message;
            return;
        }
        saved ();
        close ();
    }
}
