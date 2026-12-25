/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* The only two things the app can reach: its own manager service, and its own timers */
namespace Strata {
    public class Snapshot : Object {
        public string name;
        public string kind;
        public string comment;
        public DateTime time;
    }

    public class Entry : Object {
        public string name;
        public string kind;
        public string status;
        public uint64 size;

        public Icon icon () {
            if (kind == "folder") {
                return new ThemedIcon ("folder");
            }
            bool uncertain;
            return ContentType.get_icon (ContentType.guess (name, null, out uncertain));
        }

        /* What happened to it since the snapshot */
        public string change () {
            switch (status) {
                case "deleted":
                    return _("Deleted");
                case "changed":
                    return _("Changed");
                default:
                    return "";
            }
        }

        /* Folders first, then by name, as in Files */
        public static int compare (Entry a, Entry b) {
            var folders = (int) (b.kind == "folder") - (int) (a.kind == "folder");
            return folders != 0 ? folders : compare_names (a, b);
        }

        public static int compare_names (Entry a, Entry b) {
            return strcmp (a.name.collate_key_for_filename (), b.name.collate_key_for_filename ());
        }
    }

    /* What an item was over a run of snapshots that all held the same thing */
    public class Version : Object {
        public string name = "";
        public bool present;
        public string kind_of = "";
        public bool current;
        public uint64 size;
        public int count;
        public DateTime? time;

        public static Version from (Json.Object item) {
            var version = new Version () {
                present = item.get_boolean_member ("present"),
                kind_of = item.get_null_member ("type") ? "" : item.get_string_member ("type"),
                size = item.get_int_member ("size")
            };
            if (item.has_member ("name")) {
                version.name = item.get_string_member ("name");
                version.current = item.get_boolean_member ("current");
                version.count = (int) item.get_int_member ("count");
                version.time = new DateTime.from_unix_local (item.get_int_member ("time"));
            }
            return version;
        }

        /* The newest snapshot holding it */
        public string when () {
            return time.format (Granite.DateTime.get_default_date_format (true, true, true)
                                + ", " + Granite.DateTime.get_default_time_format ());
        }

        public string detail (bool is_now) {
            string[] parts = {};
            if (!present) {
                parts += is_now ? _("Deleted") : _("Did not exist");
            } else {
                if (kind_of != "folder") {
                    parts += format_size (size);
                }
                if (current && !is_now) {
                    parts += _("Same as now");
                }
            }
            if (count > 1) {
                parts += ngettext ("in %d snapshot", "in %d snapshots", count).printf (count);
            }
            return string.joinv (" · ", parts);
        }
    }

    public class Status : Object {
        public bool supported;
        public uint64 free;
        public string? rollback;
        public Json.Object keep;
        public GenericArray<Snapshot> snapshots = new GenericArray<Snapshot> ();
    }

    public class Client : Object {
        private const string NAME = "com.oculusdesktop.Services.com.oculusdesktop.strata.manager";
        private const string OBJECT = "/com/oculusdesktop/Strata";
        private const string INTERFACE = "com.oculusdesktop.Strata";
        private const string SCHEDULES = "com.oculusdesktop.AppSchedules";
        private const string SCHEDULES_OBJECT = "/com/oculusdesktop/AppSchedules";

        private DBusConnection bus;

        public signal void changed ();

        public Client () throws Error {
            bus = Bus.get_sync (BusType.SESSION);
            bus.signal_subscribe (NAME, INTERFACE, "Changed", OBJECT, null, DBusSignalFlags.NONE, () => changed ());
        }

        private async Variant call (string method, Variant? arguments = null) throws Error {
            try {
                // A password prompt may be up, so no time limit
                return yield bus.call (NAME, OBJECT, INTERFACE, method, arguments, null, DBusCallFlags.NONE, int.MAX);
            } catch (Error e) {
                DBusError.strip_remote_error (e);
                throw e;
            }
        }

        private static Json.Node parse (Variant reply) throws Error {
            return Json.from_string (reply.get_child_value (0).get_string ());
        }

        public async Status status () throws Error {
            var object = parse (yield call ("GetStatus")).get_object ();
            var status = new Status () {
                supported = object.get_boolean_member ("supported"),
                free = object.get_int_member ("free"),
                rollback = object.get_null_member ("rollback") ? null : object.get_string_member ("rollback"),
                keep = object.get_object_member ("keep")
            };
            // Newest first
            var list = object.get_array_member ("snapshots");
            for (var i = (int) list.get_length () - 1; i >= 0; i--) {
                var item = list.get_object_element (i);
                status.snapshots.add (new Snapshot () {
                    name = item.get_string_member ("name"),
                    kind = item.get_string_member ("kind"),
                    comment = item.get_string_member ("comment"),
                    time = new DateTime.from_unix_local (item.get_int_member ("time"))
                });
            }
            return status;
        }

        /* The manager's own answer, as it is */
        public async string list_json (string snapshot, string folder) throws Error {
            var reply = yield call ("ListDirectory", new Variant ("(ss)", snapshot, folder));
            return reply.get_child_value (0).get_string ();
        }

        public async GenericArray<Entry> list (string snapshot, string folder) throws Error {
            var array = Json.from_string (yield list_json (snapshot, folder)).get_array ();
            var entries = new GenericArray<Entry> ();
            foreach (var node in array.get_elements ()) {
                var item = node.get_object ();
                entries.add (new Entry () {
                    name = item.get_string_member ("name"),
                    kind = item.get_string_member ("type"),
                    status = item.get_string_member ("status"),
                    size = item.get_int_member ("size")
                });
            }
            return entries;
        }

        /* The new snapshot's name */
        public async string create (string comment = "") throws Error {
            var reply = yield call ("CreateSnapshot", new Variant ("(s)", comment));
            return reply.get_child_value (0).get_string ();
        }

        public async void remove (string snapshot) throws Error {
            yield call ("DeleteSnapshot", new Variant ("(s)", snapshot));
        }

        public async Version[] history (string path, out Version current) throws Error {
            var object = parse (yield call ("History", new Variant ("(s)", path))).get_object ();
            current = Version.from (object.get_object_member ("current"));
            Version[] versions = {};
            foreach (var node in object.get_array_member ("versions").get_elements ()) {
                versions += Version.from (node.get_object ());
            }
            return versions;
        }

        public async void browse_folder (string snapshot, string folder) throws Error {
            yield call ("BrowseFolder", new Variant ("(ss)", snapshot, folder));
        }

        public async void browse (string snapshot) throws Error {
            yield call ("Browse", new Variant ("(s)", snapshot));
        }

        /* The name the file that was there is now kept under, or "" */
        public async string restore (string snapshot, string path) throws Error {
            var reply = yield call ("Restore", new Variant ("(ss)", snapshot, path));
            return reply.get_child_value (0).get_string ();
        }

        public async void comment (string snapshot, string text) throws Error {
            yield call ("SetComment", new Variant ("(ss)", snapshot, text));
        }

        public async void retain (string schedule, uint keep) throws Error {
            yield call ("SetRetention", new Variant ("(su)", schedule, keep));
        }

        public async void rollback (string snapshot) throws Error {
            yield call ("ScheduleRollback", new Variant ("(s)", snapshot));
        }

        public async void restart () throws Error {
            yield call ("Restart");
        }

        public async void cancel_rollback () throws Error {
            yield call ("CancelRollback");
        }

        private async Variant schedules_call (string method, Variant? arguments = null) throws Error {
            try {
                return yield bus.call (SCHEDULES, SCHEDULES_OBJECT, SCHEDULES, method, arguments, null,
                                       DBusCallFlags.NONE, -1);
            } catch (Error e) {
                DBusError.strip_remote_error (e);
                throw e;
            }
        }

        public async GenericArray<Schedule> schedules () throws Error {
            var result = new GenericArray<Schedule> ();
            foreach (var node in parse (yield schedules_call ("List")).get_array ().get_elements ()) {
                var item = node.get_object ();
                if (item.get_string_member ("service") != "snapshot") {
                    continue;
                }
                var schedule = new Schedule () {
                    name = item.get_string_member ("schedule"),
                    enabled = item.get_boolean_member ("enabled")
                };
                foreach (var key in new string[] { "OnCalendar", "Cron", "AfterStart" }) {
                    foreach (var value in item.get_array_member (key).get_elements ()) {
                        schedule.times.add (Time.parse (key, value.get_string ()));
                    }
                }
                result.add (schedule);
            }
            return result;
        }

        public async void save_schedule (Schedule schedule) throws Error {
            if (schedule.enabled) {
                // Asks for the password once, if snapshots haven't been allowed yet
                yield call ("PrepareSchedule", new Variant ("(s)", schedule.name));
            }
            string[] calendar = {}, cron = {}, after = {};
            foreach (unowned var time in schedule.times.data) {
                switch (time.key ()) {
                    case "Cron":
                        cron += time.expression ();
                        break;
                    case "AfterStart":
                        after += time.expression ();
                        break;
                    default:
                        calendar += time.expression ();
                        break;
                }
            }
            yield schedules_call ("Set", new Variant ("(ss^as^as^asb)", "snapshot", schedule.name, calendar, cron,
                                                      after, schedule.enabled));
        }

        public async void remove_schedule (string name) throws Error {
            yield schedules_call ("Remove", new Variant ("(ss)", "snapshot", name));
        }

        /* The soonest snapshot any schedule will take, or null */
        public async DateTime? next_run () throws Error {
            var reply = yield schedules_call ("GetNextRuns");
            var object = parse (reply).get_object ();
            int64 soonest = 0;
            foreach (unowned var member in object.get_members ()) {
                var when = object.get_int_member (member);
                if (member.has_prefix ("snapshot.") && when > 0 && (soonest == 0 || when < soonest)) {
                    soonest = when;
                }
            }
            return soonest == 0 ? null : new DateTime.from_unix_local (soonest);
        }
    }
}
