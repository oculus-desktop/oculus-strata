/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* What a program outside the sandbox may ask of Strata. The manager serves only Strata's own app, so the computer's
 * agent launcher asks here and the app passes it on. Only what it needs to take a snapshot and to undo from one:
 * nothing that deletes or rolls back. */
[DBus (name = "com.oculusdesktop.strata.Snapshots")]
public class Strata.SnapshotsApi : Object {
    [DBus (visible = false)]
    public const string PATH = "/com/oculusdesktop/strata/Snapshots";

    private Client client;

    /* Around every call, so the app stays while it waits (for a password, say) */
    [DBus (visible = false)]
    public signal void started ();
    [DBus (visible = false)]
    public signal void finished ();

    public SnapshotsApi (Client client) {
        this.client = client;
    }

    public async string create_snapshot (string comment) throws Error {
        started ();
        try {
            return yield client.create (comment);
        } finally {
            finished ();
        }
    }

    public async string restore (string snapshot, string path) throws Error {
        started ();
        try {
            return yield client.restore (snapshot, path);
        } finally {
            finished ();
        }
    }

    public async string list_directory (string snapshot, string folder) throws Error {
        started ();
        try {
            return yield client.list_json (snapshot, folder);
        } finally {
            finished ();
        }
    }
}
