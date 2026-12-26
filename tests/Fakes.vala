// Stand-ins for Strata's manager and the schedules service, and what the tests of the client and windows share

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
    [DBus (visible = false)]
    public string status_json;

    private void record (string call) throws Error {
        if (refuse != "" && call.has_prefix (refuse)) {
            throw new IOError.PERMISSION_DENIED ("Not allowed: " + refuse);
        }
        calls.add (call);
    }

    public string get_status () throws Error {
        record ("GetStatus");
        return status_json ?? """{"supported": true, "free": 5000, "rollback": null, "keep": {"daily": 3},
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

    public string create_snapshot (string comment) throws Error {
        record ("CreateSnapshot");
        return "manual-20200101-000000";
    }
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

static string names (Gtk.SelectionModel model) {
    var result = new StringBuilder ();
    for (uint i = 0; i < model.get_n_items (); i++) {
        result.append (((Strata.Entry) model.get_item (i)).name + ";");
    }
    return result.str;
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

// A session bus of the program's own with the stand-ins on it. Start it before GTK: starting a bus forks, and a fork
// with graphics drivers loaded can hang as it exits
static TestDBus test_bus;

static void start_services () {
    // A private bus hides the display, so that is put back
    var display = Environment.get_variable ("DISPLAY");
    var wayland = Environment.get_variable ("WAYLAND_DISPLAY");
    test_bus = new TestDBus (TestDBusFlags.NONE);
    test_bus.up ();
    if (display != null) {
        Environment.set_variable ("DISPLAY", display, true);
    }
    if (wayland != null) {
        Environment.set_variable ("WAYLAND_DISPLAY", wayland, true);
    }
    manager = new FakeManager ();
    timers = new FakeSchedules ();
    try {
        var bus = Bus.get_sync (BusType.SESSION);
        bus.exit_on_close = false;
        export (bus, "com.oculusdesktop.Services.com.oculusdesktop.strata.manager", "/com/oculusdesktop/Strata", manager);
        export (bus, "com.oculusdesktop.AppSchedules", "/com/oculusdesktop/AppSchedules", timers);
        client = new Strata.Client ();
    } catch (Error e) {
        error (e.message);
    }
}

// Closes what a case opened, failed or not
static void close_windows () {
    var toplevels = Gtk.Window.get_toplevels ();
    Gtk.Window[] open = {};
    for (uint i = 0; i < toplevels.get_n_items (); i++) {
        open += (Gtk.Window) toplevels.get_item (i);
    }
    foreach (unowned var window in open) {
        window.destroy ();
    }
    manager.refuse = "";
    manager.history_json = "";
    manager.status_json = null;
    manager.calls.remove_range (0, manager.calls.length);
    timers.refuse = "";
    timers.calls.remove_range (0, timers.calls.length);
}
