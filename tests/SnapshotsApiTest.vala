/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

// Strata's API for programs outside its sandbox, against a stand-in manager, all on a private bus

const string MANAGER = "com.oculusdesktop.Services.com.oculusdesktop.strata.manager";
const string APP = "com.oculusdesktop.strata";
const string API = "com.oculusdesktop.strata.Snapshots";

[DBus (name = "com.oculusdesktop.Strata")]
public class FakeMethods : Object {
    [DBus (visible = false)]
    public AsyncQueue<string> calls = new AsyncQueue<string> ();
    [DBus (visible = false)]
    public string refuse = "";

    private string answer (string call, string reply) throws Error {
        calls.push (call);
        if (refuse != "") {
            throw new IOError.PERMISSION_DENIED (refuse);
        }
        return reply;
    }

    public string create_snapshot (string comment) throws Error {
        return answer ("CreateSnapshot '%s'".printf (comment), "manual-1");
    }

    public string restore (string snapshot, string path) throws Error {
        return answer ("Restore '%s' '%s'".printf (snapshot, path), "notes (before restore)");
    }

    public string list_directory (string snapshot, string folder) throws Error {
        return answer ("ListDirectory '%s' '%s'".printf (snapshot, folder), "[]");
    }
}

// The manager, on a thread and a connection of its own
class FakeManager {
    private MainContext context = new MainContext ();
    private MainLoop loop;
    private Thread<void*> thread;
    private AsyncQueue<string> ready = new AsyncQueue<string> ();
    public FakeMethods methods = new FakeMethods ();

    public FakeManager (string address) {
        loop = new MainLoop (context);
        thread = new Thread<void*> ("manager", () => {
            context.push_thread_default ();
            try {
                var bus = new DBusConnection.for_address_sync (address,
                    DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION);
                bus.register_object ("/com/oculusdesktop/Strata", methods);
                Bus.own_name_on_connection (bus, MANAGER, BusNameOwnerFlags.NONE, () => ready.push ("ready"), null);
                loop.run ();
                bus.close_sync ();
            } catch (Error e) {
                error (e.message);
            }
            context.pop_thread_default ();
            return null;
        });
        ready.pop ();
    }

    public void stop () {
        var quit = new IdleSource ();
        quit.set_callback (() => {
            loop.quit ();
            return Source.REMOVE;
        });
        quit.attach (context);
        thread.join ();
    }
}

static TestDBus dbus;
static FakeManager manager;
static int started;
static int finished;

delegate bool Condition ();

static void wait_for (Condition condition) {
    var deadline = get_monotonic_time () + 30 * TimeSpan.SECOND;
    while (!condition ()) {
        assert_true (get_monotonic_time () < deadline);
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (1000);
        }
    }
}

// Calls `method` while the main loop runs, so a service in this process can answer
static Variant call (string name, string path, string iface, string method, Variant? arguments) throws Error {
    AsyncResult? result = null;
    DBusConnection? bus = Bus.get_sync (BusType.SESSION);
    bus.call.begin (name, path, iface, method, arguments, null, DBusCallFlags.NONE, 30000, null, (source, res) => {
        result = res;
    });
    wait_for (() => result != null);
    return bus.call.end (result);
}

static string api (string method, Variant arguments, string name) throws Error {
    var reply = call (name, Strata.SnapshotsApi.PATH, API, method, arguments);
    return reply.get_child_value (0).get_string ();
}

// An API object exported by this process, under its own connection's name, for the case that is running
static uint exported;
static string name;

static void set_up (void* fixture) {
    try {
        var bus = Bus.get_sync (BusType.SESSION);
        var object = new Strata.SnapshotsApi (new Strata.Client ());
        started = 0;
        finished = 0;
        object.started.connect (() => started++);
        object.finished.connect (() => finished++);
        name = bus.unique_name;
        exported = bus.register_object (Strata.SnapshotsApi.PATH, object);
    } catch (Error e) {
        error (e.message);
    }
}

static void tear_down (void* fixture) {
    manager.methods.refuse = "";
    while (manager.methods.calls.try_pop () != null) {}
    try {
        assert_true (Bus.get_sync (BusType.SESSION).unregister_object (exported));
    } catch (Error e) {
        error (e.message);
    }
}

static void forwards () {
    try {
        assert_cmpstr (api ("CreateSnapshot", new Variant ("(s)", "Before a session"), name), GLib.CompareOperator.EQ,
                       "manual-1");
        assert_cmpstr (manager.methods.calls.pop (), GLib.CompareOperator.EQ, "CreateSnapshot 'Before a session'");
        assert_cmpstr (api ("Restore", new Variant ("(ss)", "manual-1", "docs/notes"), name), GLib.CompareOperator.EQ,
                       "notes (before restore)");
        assert_cmpstr (manager.methods.calls.pop (), GLib.CompareOperator.EQ, "Restore 'manual-1' 'docs/notes'");
        assert_cmpstr (api ("ListDirectory", new Variant ("(ss)", "manual-1", ""), name), GLib.CompareOperator.EQ,
                       "[]");
        assert_cmpstr (manager.methods.calls.pop (), GLib.CompareOperator.EQ, "ListDirectory 'manual-1' ''");
        assert_cmpint (started, GLib.CompareOperator.EQ, 3);
        assert_cmpint (finished, GLib.CompareOperator.EQ, 3);
    } catch (Error e) {
        error (e.message);
    }
}

static void passes_errors_on () {
    try {
        manager.methods.refuse = "Not done: this needs your password";
        string[] methods = { "CreateSnapshot", "Restore", "ListDirectory" };
        foreach (unowned var method in methods) {
            var arguments = method == "CreateSnapshot" ? new Variant ("(s)", "c") : new Variant ("(ss)", "a", "b");
            try {
                api (method, arguments, name);
                assert_not_reached ();
            } catch (Error e) {
                DBusError.strip_remote_error (e);
                assert_cmpstr (e.message, GLib.CompareOperator.EQ, "Not done: this needs your password");
            }
            manager.methods.calls.pop ();
        }
        // Released after a failed call too
        assert_cmpint (started, GLib.CompareOperator.EQ, 3);
        assert_cmpint (finished, GLib.CompareOperator.EQ, 3);
    } catch (Error e) {
        error (e.message);
    }
}

static void offers_nothing_else () {
    try {
        var reply = call (name, Strata.SnapshotsApi.PATH, "org.freedesktop.DBus.Introspectable", "Introspect", null);
        var node = new DBusNodeInfo.for_xml (reply.get_child_value (0).get_string ());
        var iface = node.lookup_interface (API);
        string[] methods = {};
        foreach (unowned var method in iface.methods) {
            methods += method.name;
        }
        assert_cmpuint (methods.length, GLib.CompareOperator.EQ, 3);
        assert_cmpuint (iface.signals.length, GLib.CompareOperator.EQ, 0);
        assert_null (iface.lookup_method ("DeleteSnapshot"));
        assert_null (iface.lookup_method ("ScheduleRollback"));
    } catch (Error e) {
        error (e.message);
    }
}

// The real app, started by the bus for a call, as Flatpak's exported service file starts it
static void starts_for_a_call () {
    if (Environment.get_variable ("WAYLAND_DISPLAY") == null && Environment.get_variable ("DISPLAY") == null) {
        Test.skip ("no display to start the app on");
        return;
    }
    try {
        assert_cmpstr (api ("CreateSnapshot", new Variant ("(s)", "from outside"), APP), GLib.CompareOperator.EQ,
                       "manual-1");
        assert_cmpstr (manager.methods.calls.pop (), GLib.CompareOperator.EQ, "CreateSnapshot 'from outside'");
        // With nothing more to do, it goes again
        wait_for (() => {
            try {
                var reply = call ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                                  "NameHasOwner", new Variant ("(s)", APP));
                return !reply.get_child_value (0).get_boolean ();
            } catch (Error e) {
                error (e.message);
            }
        });
    } catch (Error e) {
        error (e.message);
    }
}

public static int main (string[] args) {
    Test.init (ref args);

    var services = "";
    try {
        services = DirUtils.make_tmp ("strata-services-XXXXXX");
        FileUtils.set_contents (Path.build_filename (services, APP + ".service"),
            "[D-BUS Service]\nName=%s\nExec=%s --gapplication-service\n".printf (
                APP, Environment.get_variable ("STRATA_BINARY")));
    } catch (Error e) {
        error (e.message);
    }
    // The private bus takes these out of the environment, and the app it starts for a call needs them
    var display = Environment.get_variable ("DISPLAY");
    var wayland = Environment.get_variable ("WAYLAND_DISPLAY");
    dbus = new TestDBus (TestDBusFlags.NONE);
    dbus.add_service_dir (services);
    dbus.up ();
    try {
        // Stopping the private bus at the end must not end the test
        Bus.get_sync (BusType.SESSION).exit_on_close = false;
        var variables = new VariantBuilder (new VariantType ("a{ss}"));
        if (display != null) {
            Environment.set_variable ("DISPLAY", display, true);
            variables.add ("{ss}", "DISPLAY", display);
        }
        if (wayland != null) {
            Environment.set_variable ("WAYLAND_DISPLAY", wayland, true);
            variables.add ("{ss}", "WAYLAND_DISPLAY", wayland);
        }
        Bus.get_sync (BusType.SESSION).call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus",
            "org.freedesktop.DBus", "UpdateActivationEnvironment", new Variant ("(a{ss})", variables), null,
            DBusCallFlags.NONE, -1);
    } catch (Error e) {
        error (e.message);
    }
    manager = new FakeManager (dbus.get_bus_address ());

    var suite = new TestSuite ("api");
    suite.add (new TestCase ("forwards", set_up, (fixture) => forwards (), tear_down));
    suite.add (new TestCase ("errors", set_up, (fixture) => passes_errors_on (), tear_down));
    suite.add (new TestCase ("nothing-else", set_up, (fixture) => offers_nothing_else (), tear_down));
    TestSuite.get_root ().add_suite ((owned) suite);
    Test.add_func ("/api/starts-for-a-call", starts_for_a_call);
    var status = Test.run ();

    manager.stop ();
    dbus.stop ();
    FileUtils.unlink (Path.build_filename (services, APP + ".service"));
    DirUtils.remove (services);
    return status;
}
