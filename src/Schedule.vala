/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* A schedule as the editor shows it: named, with any number of times, each a simple choice or an expression */
namespace Strata {
    public enum TimeKind {
        HOURLY,
        DAILY,
        WEEKDAYS,
        WEEKLY,
        CALENDAR,
        CRON,
        AFTER_SIGN_IN
    }

    public class Time : Object {
        public TimeKind kind;
        /* HH:MM for daily and weekly kinds, else the expression */
        public string value = "";

        public Time (TimeKind kind, string value = "") {
            this.kind = kind;
            this.value = value;
        }

        /* Reads back what `expression` wrote; anything else is shown as it is */
        public static Time parse (string key, string text) {
            if (key == "Cron") {
                return new Time (TimeKind.CRON, text);
            }
            if (key == "AfterStart") {
                return new Time (TimeKind.AFTER_SIGN_IN, text);
            }
            if (text == "hourly") {
                return new Time (TimeKind.HOURLY);
            }
            if (text == "daily") {
                return new Time (TimeKind.DAILY, "00:00");
            }
            if (text == "weekly") {
                return new Time (TimeKind.WEEKLY, "00:00");
            }
            MatchInfo match;
            if (/^(Mon\.\.Fri |Mon )?\*-\*-\* ([0-2][0-9]:[0-5][0-9])$/.match (text, 0, out match)) {
                var days = match.fetch (1) ?? "";
                var kind = days == "" ? TimeKind.DAILY : (days == "Mon " ? TimeKind.WEEKLY : TimeKind.WEEKDAYS);
                return new Time (kind, match.fetch (2));
            }
            return new Time (TimeKind.CALENDAR, text);
        }

        public string key () {
            return kind == TimeKind.CRON ? "Cron" : (kind == TimeKind.AFTER_SIGN_IN ? "AfterStart" : "OnCalendar");
        }

        public string expression () {
            var clock = value.strip () == "" ? "00:00" : value.strip ();
            if (/^[0-9]:[0-5][0-9]$/.match (clock)) {
                clock = "0" + clock;
            }
            switch (kind) {
                case TimeKind.HOURLY:
                    return "hourly";
                case TimeKind.DAILY:
                    return "*-*-* " + clock;
                case TimeKind.WEEKDAYS:
                    return "Mon..Fri *-*-* " + clock;
                case TimeKind.WEEKLY:
                    return "Mon *-*-* " + clock;
                default:
                    return value.strip ();
            }
        }

        public string describe () {
            switch (kind) {
                case TimeKind.HOURLY:
                    return _("Every hour");
                case TimeKind.DAILY:
                    return _("Every day at %s").printf (value);
                case TimeKind.WEEKDAYS:
                    return _("Weekdays at %s").printf (value);
                case TimeKind.WEEKLY:
                    return _("Mondays at %s").printf (value);
                case TimeKind.CRON:
                    return _("Cron: %s").printf (value);
                case TimeKind.AFTER_SIGN_IN:
                    return _("%s after sign-in").printf (value);
                default:
                    return value;
            }
        }
    }

    public class Schedule : Object {
        public string name;
        public bool enabled;
        public GenericArray<Time> times = new GenericArray<Time> ();

        public string title () {
            switch (name) {
                case "hourly":
                    return _("Hourly");
                case "daily":
                    return _("Daily");
                case "weekly":
                    return _("Weekly");
                case "signin":
                    return _("At sign-in");
                default:
                    return kind_title (name);
            }
        }

        public string summary () {
            string[] parts = {};
            for (var i = 0; i < times.length; i++) {
                parts += times[i].describe ();
            }
            return string.joinv (", ", parts);
        }

        /* The name a snapshot carries, as a person reads it */
        public static string kind_title (string kind) {
            switch (kind) {
                case "manual":
                    return _("Taken by you");
                case "before":
                    return _("Before rollback");
                case "hourly":
                    return _("Hourly");
                case "daily":
                    return _("Daily");
                case "weekly":
                    return _("Weekly");
                case "signin":
                    return _("Sign-in");
                default:
                    var words = kind.replace ("-", " ");
                    return words.substring (0, 1).up () + words.substring (1);
            }
        }

        /* A schedule's unit-safe name from what was typed. "manual" and "before" are taken. */
        public static string slug (string title, GenericArray<Schedule> existing) {
            var text = new StringBuilder ();
            foreach (var c in title.down ().to_utf8 ()) {
                if (c.isalnum () && ((uint8) c) < 128) {
                    text.append_c (c);
                } else if (text.len > 0 && text.str[text.len - 1] != '-') {
                    text.append_c ('-');
                }
            }
            var base_name = text.str.length > 24 ? text.str.substring (0, 24) : text.str;
            while (base_name.has_suffix ("-")) {
                base_name = base_name.substring (0, base_name.length - 1);
            }
            if (base_name == "" || !base_name[0].isalpha () || base_name == "manual" || base_name == "before") {
                base_name = "schedule";
            }
            var name = base_name;
            for (var number = 2; taken (name, existing); number++) {
                name = "%s-%d".printf (base_name, number);
            }
            return name;
        }

        private static bool taken (string name, GenericArray<Schedule> existing) {
            for (var i = 0; i < existing.length; i++) {
                if (existing[i].name == name) {
                    return true;
                }
            }
            return false;
        }
    }
}
