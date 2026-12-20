/* SPDX-License-Identifier: GPL-3.0-or-later */

using Strata;

void main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/times-read-back", () => {
        foreach (var expression in new string[] { "hourly", "*-*-* 09:30", "Mon..Fri *-*-* 17:00",
                                                  "Mon *-*-* 08:15", "Sat *-*-1..7 18:00" }) {
            assert (Strata.Time.parse ("OnCalendar", expression).expression () == expression);
        }
        assert (Strata.Time.parse ("OnCalendar", "daily").expression () == "*-*-* 00:00");
        assert (Strata.Time.parse ("Cron", "0 17 * * 5").key () == "Cron");
        assert (Strata.Time.parse ("AfterStart", "2min").key () == "AfterStart");
        assert (new Strata.Time (TimeKind.DAILY, "9:05").expression () == "*-*-* 09:05");
    });

    Test.add_func ("/names", () => {
        var existing = new GenericArray<Schedule> ();
        assert (Schedule.slug ("Work days!", existing) == "work-days");
        assert (Schedule.slug ("Manual", existing) == "schedule");
        assert (Schedule.slug ("12 o'clock", existing) == "schedule");
        existing.add (new Schedule () { name = "schedule" });
        assert (Schedule.slug ("", existing) == "schedule-2");
    });

    Test.run ();
}
