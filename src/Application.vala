/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

public class Strata.Application : Gtk.Application {
    public Application () {
        Object (application_id: "com.oculusdesktop.strata", flags: ApplicationFlags.DEFAULT_FLAGS);
    }

    private uint snapshots_api;

    /* What programs outside the sandbox may ask for (see SnapshotsApi). Calling it starts the app without a window. */
    protected override bool dbus_register (DBusConnection connection, string object_path) throws Error {
        base.dbus_register (connection, object_path);
        var api = new SnapshotsApi (new Client ());
        api.started.connect (hold);
        api.finished.connect (release);
        snapshots_api = connection.register_object (SnapshotsApi.PATH, api);
        return true;
    }

    protected override void dbus_unregister (DBusConnection connection, string object_path) {
        if (snapshots_api != 0) {
            connection.unregister_object (snapshots_api);
            snapshots_api = 0;
        }
        base.dbus_unregister (connection, object_path);
    }

    protected override void startup () {
        base.startup ();
        Granite.init ();
        // Stays a while after a call, for the next one
        if (ApplicationFlags.IS_SERVICE in flags) {
            inactivity_timeout = 10000;
        }

        var quit = new SimpleAction ("quit", null);
        quit.activate.connect (() => this.quit ());
        add_action (quit);
        set_accels_for_action ("app.quit", { "<Control>q" });
        set_accels_for_action ("win.close", { "<Control>w" });
        set_accels_for_action ("win.back", { "<Alt>Left" });
        set_accels_for_action ("win.forward", { "<Alt>Right" });
        set_accels_for_action ("win.up", { "<Alt>Up" });
        set_accels_for_action ("win.search", { "<Control>f" });
        set_accels_for_action ("win.take", { "<Control>n" });
        set_accels_for_action ("win.location", { "<Control>l" });
        set_accels_for_action ("win.view-mode::grid", { "<Control>1" });
        set_accels_for_action ("win.view-mode::list", { "<Control>2" });
        set_accels_for_action ("win.view-mode::columns", { "<Control>3" });
    }

    /* "File History…" in Files starts a process of its own for this: it has to live while the dialog is open, as what
     * was clicked is only handed to it for that long */
    private string[] history_of = {};

    protected override void activate () {
        if (history_of.length > 0) {
            try {
                var client = new Client ();
                foreach (unowned var item in history_of) {
                    var file = File.new_for_commandline_arg (item);
                    var dialog = new HistoryDialog (client, HistoryDialog.relative_to_home (file), file.get_basename ()) {
                        application = this
                    };
                    dialog.present ();
                }
            } catch (Error e) {
                critical ("No session bus: %s", e.message);
            }
            return;
        }

        if (active_window == null) {
            try {
                new MainWindow (this, new Client ()).present ();
            } catch (Error e) {
                critical ("No session bus: %s", e.message);
            }
        } else {
            active_window.present ();
        }
    }

    public static int main (string[] args) {
        Intl.setlocale (LocaleCategory.ALL, "");
        Intl.textdomain ("com.oculusdesktop.strata");
        var application = new Application ();
        if (args.length > 2 && args[1] == "--history") {
            application.flags |= ApplicationFlags.NON_UNIQUE;
            // A handful at most: each is a window
            application.history_of = args[2:int.min (args.length, 7)];
            return application.run ({ args[0] });
        }
        return application.run (args);
    }
}
