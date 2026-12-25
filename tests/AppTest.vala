// The app's client and windows, talking to fake services on the session bus

[DBus (name = "com.oculusdesktop.Strata")]
public class FakeManager : Object {
    public signal void changed ();

    [DBus (visible = false)]
    public GenericArray<string> calls = new GenericArray<string> ();
    // A method that is refused, with what it says
    [DBus (visible = false)]
    public string refuse = "";
    [DBus (visible = false)]
    public string history_json = "";

    private void record (string call) throws Error {
        if (refuse != "" && call.has_prefix (refuse)) {
            throw new IOError.PERMISSION_DENIED ("Not allowed: " + refuse);
        }
        calls.add (call);
    }

    public string get_status () throws Error {
        record ("GetStatus");
        return """{"supported": true, "free": 5000, "rollback": null, "keep": {"daily": 3},
                   "snapshots": [{"name": "old", "kind": "daily", "comment": "", "time": 1000},
                                 {"name": "new", "kind": "manual", "comment": "before update", "time": 2000}]}""";
    }

    public string list_directory (string snapshot, string folder) throws Error {
        record ("ListDirectory %s '%s'".printf (snapshot, folder));
        switch (folder) {
            case "":
                return """[{"name": "notes.txt", "type": "file", "status": "changed", "size": 12},
                           {"name": "Music", "type": "folder", "status": "same", "size": 0},
                           {"name": "Docs", "type": "folder", "status": "deleted", "size": 0}]""";
            case "Docs":
                return """[{"name": "letter", "type": "file", "status": "deleted", "size": 3},
                           {"name": "Old", "type": "folder", "status": "same", "size": 0}]""";
            default:
                return "[]";
        }
    }

    public string history (string path) throws Error {
        record ("History " + path);
        return history_json;
    }

    public string restore (string snapshot, string path) throws Error {
        record ("Restore %s %s".printf (snapshot, path));
        return "notes (kept).txt";
    }

    public void create_snapshot (string comment) throws Error { record ("CreateSnapshot"); }
    public void delete_snapshot (string name) throws Error { record ("DeleteSnapshot " + name); }
    public void browse_folder (string s, string f) throws Error { record ("BrowseFolder %s '%s'".printf (s, f)); }
    public void browse (string snapshot) throws Error { record ("Browse " + snapshot); }
    public void set_comment (string s, string text) throws Error { record ("SetComment %s %s".printf (s, text)); }
    public void set_retention (string s, uint keep) throws Error { record ("SetRetention %s %u".printf (s, keep)); }
    public void schedule_rollback (string s) throws Error { record ("ScheduleRollback " + s); }
    public void restart () throws Error { record ("Restart"); }
    public void cancel_rollback () throws Error { record ("CancelRollback"); }
    public void prepare_schedule (string name) throws Error { record ("PrepareSchedule " + name); }
}

[DBus (name = "com.oculusdesktop.AppSchedules")]
public class FakeSchedules : Object {
    [DBus (visible = false)]
    public GenericArray<string> calls = new GenericArray<string> ();
    [DBus (visible = false)]
    public string refuse = "";

    public string list () throws Error {
        return """[{"service": "snapshot", "schedule": "daily", "enabled": true,
                    "OnCalendar": ["*-*-* 09:30"], "Cron": [], "AfterStart": ["5min"]},
                   {"service": "backup", "schedule": "other", "enabled": true,
                    "OnCalendar": [], "Cron": [], "AfterStart": []}]""";
    }

    public void set (string service, string name, string[] calendar, string[] cron, string[] after, bool enabled)
        throws Error {
        if (refuse != "") {
            throw new IOError.INVALID_ARGUMENT (refuse);
        }
        calls.add ("Set %s %s [%s] [%s] [%s] %s".printf (
            service, name, string.joinv ("; ", calendar), string.joinv ("; ", cron), string.joinv ("; ", after),
            enabled.to_string ()
        ));
    }

    public void remove (string service, string name) throws Error {
        calls.add ("Remove %s %s".printf (service, name));
    }

    public string get_next_runs () throws Error {
        return """{"snapshot.weekly": 9000, "snapshot.daily": 7000, "snapshot.off": 0, "backup.x": 10}""";
    }
}

static FakeManager manager;
static FakeSchedules timers;
static Strata.Client client;

delegate bool Condition ();

static void wait_for (Condition condition) {
    var deadline = get_monotonic_time () + 10 * TimeSpan.SECOND;
    while (!condition ()) {
        assert_true (get_monotonic_time () < deadline);
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (1000);
        }
    }
}

static bool called (GenericArray<string> calls, string call) {
    foreach (unowned var made in calls.data) {
        if (made == call) {
            return true;
        }
    }
    return false;
}

static void collect (Gtk.Widget root, Type type, GenericArray<Gtk.Widget> found) {
    if (root.get_type ().is_a (type)) {
        found.add (root);
    }
    for (var child = root.get_first_child (); child != null; child = child.get_next_sibling ()) {
        collect (child, type, found);
    }
}

static GenericArray<Gtk.Widget> all (Gtk.Widget root, Type type) {
    var found = new GenericArray<Gtk.Widget> ();
    collect (root, type, found);
    return found;
}

static Gtk.Button? button (Gtk.Widget root, string label) {
    var buttons = all (root, typeof (Gtk.Button));
    foreach (unowned var widget in buttons.data) {
        if (((Gtk.Button) widget).label == label) {
            return (Gtk.Button) widget;
        }
    }
    return null;
}

static Gtk.Button? icon_button (Gtk.Widget root, string tooltip) {
    var buttons = all (root, typeof (Gtk.Button));
    foreach (unowned var widget in buttons.data) {
        if (widget.tooltip_text == tooltip) {
            return (Gtk.Button) widget;
        }
    }
    return null;
}

static bool has_text (Gtk.Widget root, string text) {
    var labels = all (root, typeof (Gtk.Label));
    foreach (unowned var widget in labels.data) {
        if (text in ((Gtk.Label) widget).label) {
            return true;
        }
    }
    return false;
}

static void client_status_and_listing () {
    bool done = false;
    client_checks.begin ((obj, res) => {
        client_checks.end (res);
        done = true;
    });
    wait_for (() => done);
}

static async void client_checks () {
    try {
        var status = yield client.status ();
        assert_true (status.supported);
        assert_null (status.rollback);
        assert_cmpint ((int) status.free, EQ, 5000);
        // Newest first
        assert_cmpstr (status.snapshots[0].name, EQ, "new");
        assert_cmpstr (status.snapshots[1].name, EQ, "old");

        var entries = yield client.list ("new", "");
        entries.sort (Strata.Entry.compare);
        assert_cmpstr (entries[0].name, EQ, "Docs");
        assert_cmpstr (entries[1].name, EQ, "Music");
        assert_cmpstr (entries[2].name, EQ, "notes.txt");
        assert_cmpstr (entries[0].change (), EQ, "Deleted");
        assert_cmpstr (entries[1].change (), EQ, "");
        assert_cmpstr (entries[2].change (), EQ, "Changed");
        assert_true (entries[0].icon ().equal (new ThemedIcon ("folder")));

        var next = yield client.next_run ();
        assert_cmpint ((int) next.to_unix (), EQ, 7000);

        yield client.create ();
        yield client.remove ("old");
        yield client.browse ("old");
        yield client.comment ("old", "kept");
        yield client.rollback ("old");
        yield client.restart ();
        yield client.cancel_rollback ();
    } catch (Error e) {
        error (e.message);
    }
    foreach (unowned var call in new string[] {
        "CreateSnapshot", "DeleteSnapshot old", "Browse old", "SetComment old kept", "ScheduleRollback old",
        "Restart", "CancelRollback"
    }) {
        assert_true (called (manager.calls, call));
    }

    // A refusal arrives as the service worded it, without D-Bus's prefix
    manager.refuse = "CreateSnapshot";
    try {
        yield client.create ();
        assert_not_reached ();
    } catch (Error e) {
        assert_cmpstr (e.message, EQ, "Not allowed: CreateSnapshot");
    }
    manager.refuse = "";

    bool heard = false;
    var id = client.changed.connect (() => {
        heard = true;
        client_checks.callback ();
    });
    Idle.add (() => {
        manager.changed ();
        return Source.REMOVE;
    });
    yield;
    assert_true (heard);
    client.disconnect (id);
}

static void history () {
    manager.history_json = """{"current": {"present": true, "type": "file", "size": 20},
        "versions": [
            {"present": true, "type": "file", "size": 20, "name": "s3", "current": true, "count": 1, "time": 3000},
            {"present": true, "type": "file", "size": 10, "name": "s2", "current": false, "count": 4, "time": 2000},
            {"present": false, "type": null, "size": 0, "name": "s1", "current": false, "count": 1, "time": 1000}]}""";
    var dialog = new Strata.HistoryDialog (client, "Docs/notes.txt", "notes.txt");
    dialog.present ();
    assert_true (has_text (dialog, "Home › Docs"));
    var rows = (Gtk.ListBox) all (dialog, typeof (Gtk.ListBox))[0];
    wait_for (() => rows.get_row_at_index (3) != null);

    assert_true (has_text (rows.get_row_at_index (1), "Same as now"));
    assert_true (has_text (rows.get_row_at_index (2), "in 4 snapshots"));
    assert_true (has_text (rows.get_row_at_index (3), "Did not exist"));
    // Only a version that differs from now can be restored
    assert_null (button (rows.get_row_at_index (1), "Restore"));
    assert_null (button (rows.get_row_at_index (3), "Restore"));

    var open = button (dialog, "Open in Files");
    assert_false (open.sensitive);
    rows.select_row (rows.get_row_at_index (3));
    assert_false (open.sensitive);
    rows.select_row (rows.get_row_at_index (2));
    assert_true (open.sensitive);
    open.clicked ();
    wait_for (() => called (manager.calls, "BrowseFolder s2 'Docs'"));

    button (rows.get_row_at_index (2), "Restore").clicked ();
    wait_for (() => has_text (dialog, "What was there before is kept as “notes (kept).txt”"));
    assert_true (called (manager.calls, "Restore s2 Docs/notes.txt"));

    wait_for (() => rows.get_row_at_index (3) != null);
    manager.refuse = "Restore";
    var restore = button (rows.get_row_at_index (2), "Restore");
    restore.clicked ();
    wait_for (() => has_text (dialog, "Not allowed: Restore"));
    assert_true (restore.sensitive);
    manager.refuse = "";
    dialog.close ();
}

static void history_empty () {
    var outside = new Strata.HistoryDialog (client, "", "passwd");
    assert_cmpstr (((Gtk.Stack) all (outside, typeof (Gtk.Stack))[0]).visible_child_name, EQ, "none");
    assert_true (has_text (outside, "Only items in your home folder have a history."));
    outside.close ();

    manager.refuse = "History";
    var failed = new Strata.HistoryDialog (client, "a", "a");
    wait_for (() => has_text (failed, "Not allowed: History"));
    failed.close ();
    manager.refuse = "";

    var home = File.new_for_path (Environment.get_home_dir ());
    assert_cmpstr (Strata.HistoryDialog.relative_to_home (home.get_child ("a").get_child ("b")), EQ, "a/b");
    assert_cmpstr (Strata.HistoryDialog.relative_to_home (File.new_for_path ("/etc/passwd")), EQ, "");
}

static Gtk.SelectionModel column_model (Strata.ColumnsView view, uint index) {
    var lists = all (view, typeof (Gtk.ListView));
    return ((Gtk.ListView) lists[index]).model;
}

static string names (Gtk.SelectionModel model) {
    var result = new StringBuilder ();
    for (uint i = 0; i < model.get_n_items (); i++) {
        result.append (((Strata.Entry) model.get_item (i)).name + ";");
    }
    return result.str;
}

static void columns () {
    var view = new Strata.ColumnsView (client);
    var window = new Gtk.Window () { child = view, default_width = 700, default_height = 400 };
    window.present ();
    string went = "-";
    string failure = "";
    view.navigate.connect ((folder) => went = folder);
    view.failed.connect ((e) => failure = e.message);

    view.open ("new", "Docs");
    assert_cmpstr (view.active_folder, EQ, "Docs");
    wait_for (() => column_model (view, 0).get_n_items () == 3 && column_model (view, 1).get_n_items () == 2);
    assert_cmpstr (names (column_model (view, 0)), EQ, "Docs;Music;notes.txt;");
    // The way to the open folder is marked in its parent
    assert_true (column_model (view, 0).is_selected (0));

    view.changed_only = true;
    view.refilter ();
    assert_cmpstr (names (column_model (view, 0)), EQ, "Docs;notes.txt;");
    view.changed_only = false;
    view.query = "let";
    view.refilter ();
    // Searching narrows only the deepest folder
    assert_cmpstr (names (column_model (view, 0)), EQ, "Docs;Music;notes.txt;");
    assert_cmpstr (names (column_model (view, 1)), EQ, "letter;");
    view.query = "";
    view.refilter ();

    column_model (view, 1).select_item (0, true);
    assert_cmpstr (went, EQ, "Docs/Old");
    assert_cmpstr (view.active_folder, EQ, "Docs");
    column_model (view, 0).select_item (1, true);
    assert_cmpstr (went, EQ, "Music");
    column_model (view, 0).select_item (2, true);
    assert_cmpstr (went, EQ, "");

    view.open ("new", "");
    assert_cmpuint (all (view, typeof (Gtk.ListView)).length, EQ, 1);

    manager.refuse = "ListDirectory";
    view.open ("old", "");
    wait_for (() => failure == "Not allowed: ListDirectory");
    manager.refuse = "";
    view.clear ();
    assert_cmpstr (view.active_folder, EQ, "");
    window.destroy ();
}

static void location_bar () {
    var bar = new Strata.LocationBar ();
    var window = new Gtk.Window () { child = bar };
    window.present ();
    string went = "-";
    string typed = "-";
    bar.navigate.connect ((folder) => went = folder);
    bar.typed.connect ((folder) => typed = folder);
    var stack = (Gtk.Stack) bar.get_first_child ();

    bar.show_folder ("Docs/Old");
    var crumbs = new GenericArray<Gtk.Widget> ();
    var buttons = all (bar, typeof (Gtk.Button));
    foreach (unowned var widget in buttons.data) {
        // The search toggle is a button too
        if (!(widget is Gtk.ToggleButton)) {
            crumbs.add (widget);
        }
    }
    assert_cmpuint (crumbs.length, EQ, 3);
    ((Gtk.Button) crumbs[2]).clicked ();
    assert_cmpstr (went, EQ, "Docs/Old");
    ((Gtk.Button) crumbs[1]).clicked ();
    assert_cmpstr (went, EQ, "Docs");

    bar.edit ();
    assert_cmpstr (stack.visible_child_name, EQ, "entry");
    var entry = (Gtk.Entry) stack.visible_child;
    assert_cmpstr (entry.text, EQ, "~/Docs/Old");
    entry.text = "  ~//Music//Live/ ";
    entry.activate ();
    assert_cmpstr (typed, EQ, "Music/Live");
    assert_cmpstr (stack.visible_child_name, EQ, "crumbs");
    window.destroy ();
}

static Strata.ScheduleEditor editor () {
    var toplevels = Gtk.Window.get_toplevels ();
    for (uint i = 0; i < toplevels.get_n_items (); i++) {
        var window = toplevels.get_item (i) as Strata.ScheduleEditor;
        if (window != null && window.visible) {
            return window;
        }
    }
    error ("No schedule editor");
}

static void schedules () {
    var keep = Json.from_string ("""{"daily": 3}""").get_object ();
    var dialog = new Strata.ScheduleDialog (client, keep);
    dialog.present ();
    wait_for (() => icon_button (dialog, "Change times") != null);
    // Only snapshot schedules are listed
    assert_true (has_text (dialog, "Every day at 09:30, 5min after sign-in"));
    assert_cmpuint (all (dialog, typeof (Gtk.Switch)).length, EQ, 1);

    var count = (Gtk.SpinButton) all (dialog, typeof (Gtk.SpinButton))[0];
    assert_cmpint ((int) count.value, EQ, 3);
    count.value = 8;
    wait_for (() => called (manager.calls, "SetRetention daily 8"));
    assert_cmpint ((int) keep.get_int_member ("daily"), EQ, 8);

    ((Gtk.Switch) all (dialog, typeof (Gtk.Switch))[0]).active = false;
    wait_for (() => called (timers.calls, "Set snapshot daily [*-*-* 09:30] [] [5min] false"));

    // Editing keeps the name; a refused expression is shown and nothing closes
    icon_button (dialog, "Change times").clicked ();
    var edit = editor ();
    assert_false (((Gtk.Entry) all (edit, typeof (Gtk.Entry))[0]).sensitive);
    timers.refuse = "Bad expression";
    button (edit, "Save").clicked ();
    wait_for (() => has_text (edit, "Bad expression"));
    assert_true (edit.visible);
    timers.refuse = "";
    button (edit, "Remove Schedule").clicked ();
    wait_for (() => !edit.visible);
    assert_true (called (timers.calls, "Remove snapshot daily"));

    button (dialog, "Add Schedule…").clicked ();
    var add = editor ();
    ((Gtk.Entry) all (add, typeof (Gtk.Entry))[0]).text = "Work days!";
    button (add, "Add Time").clicked ();
    button (add, "Add Time").clicked ();
    var kinds = all (add, typeof (Gtk.DropDown));
    assert_cmpuint (kinds.length, EQ, 3);
    ((Gtk.DropDown) kinds[0]).selected = Strata.TimeKind.CRON;
    ((Gtk.Entry) kinds[0].get_next_sibling ()).text = "30 9 * * 1-5";
    ((Gtk.DropDown) kinds[1]).selected = Strata.TimeKind.HOURLY;
    assert_false (((Gtk.Widget) kinds[1].get_next_sibling ()).sensitive);
    ((Gtk.Button) kinds[2].get_next_sibling ().get_next_sibling ()).clicked ();
    button (add, "Save").clicked ();
    wait_for (() => called (timers.calls, "Set snapshot work-days [hourly] [30 9 * * 1-5] [] true"));
    assert_true (called (manager.calls, "PrepareSchedule work-days"));
    dialog.close ();
}

static void export (DBusConnection bus, string name, string path, Object object) {
    try {
        if (object is FakeManager) {
            bus.register_object (path, (FakeManager) object);
        } else {
            bus.register_object (path, (FakeSchedules) object);
        }
        var reply = bus.call_sync (
            "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
            new Variant ("(su)", name, 0), null, DBusCallFlags.NONE, -1
        );
        assert_cmpuint (reply.get_child_value (0).get_uint32 (), EQ, 1);
    } catch (Error e) {
        error (e.message);
    }
}

public static int main (string[] args) {
    if (Environment.get_variable ("DBUS_SESSION_BUS_ADDRESS") == null || !Gtk.init_check ()) {
        return 77;
    }
    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    Granite.init ();

    manager = new FakeManager ();
    timers = new FakeSchedules ();
    try {
        var bus = Bus.get_sync (BusType.SESSION);
        export (bus, "com.oculusdesktop.Services.com.oculusdesktop.strata.manager", "/com/oculusdesktop/Strata", manager);
        export (bus, "com.oculusdesktop.AppSchedules", "/com/oculusdesktop/AppSchedules", timers);
        client = new Strata.Client ();
    } catch (Error e) {
        error (e.message);
    }

    Test.add_func ("/client", client_status_and_listing);
    Test.add_func ("/history/versions", history);
    Test.add_func ("/history/empty", history_empty);
    Test.add_func ("/columns", columns);
    Test.add_func ("/location-bar", location_bar);
    Test.add_func ("/schedules", schedules);
    return Test.run ();
}
