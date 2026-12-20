/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

public class Strata.Application : Gtk.Application {
    public Application () {
        Object (application_id: "com.oculusdesktop.strata", flags: ApplicationFlags.DEFAULT_FLAGS);
    }

    protected override void startup () {
        base.startup ();
        Granite.init ();

        var quit = new SimpleAction ("quit", null);
        quit.activate.connect (() => this.quit ());
        add_action (quit);
        set_accels_for_action ("app.quit", { "<Control>q" });
    }

    protected override void activate () {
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
        return new Application ().run (args);
    }
}
