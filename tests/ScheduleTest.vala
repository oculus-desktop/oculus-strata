/* SPDX-License-Identifier: GPL-3.0-or-later */

using Strata;

void main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/times-read-back", () => {
        foreach (var expression in new string[] { "hourly", "*-*-* 09:30", "Mon..Fri *-*-* 17:00",
                                                  "Mon *-*-* 08:15", "Sat *-*-1..7 18:00" }) {
            assert_cmpstr (Strata.Time.parse ("OnCalendar", expression).expression (), CompareOperator.EQ, expression);
        }
        assert_cmpstr (Strata.Time.parse ("OnCalendar", "daily").expression (), CompareOperator.EQ, "*-*-* 00:00");
        assert_cmpstr (Strata.Time.parse ("Cron", "0 17 * * 5").key (), CompareOperator.EQ, "Cron");
        assert_cmpstr (Strata.Time.parse ("AfterStart", "2min").key (), CompareOperator.EQ, "AfterStart");
        assert_cmpstr (new Strata.Time (TimeKind.DAILY, "9:05").expression (), CompareOperator.EQ, "*-*-* 09:05");
    });

    Test.add_func ("/names", () => {
        var existing = new GenericArray<Schedule> ();
        assert_cmpstr (Schedule.slug ("Work days!", existing), CompareOperator.EQ, "work-days");
        assert_cmpstr (Schedule.slug ("Manual", existing), CompareOperator.EQ, "schedule");
        assert_cmpstr (Schedule.slug ("12 o'clock", existing), CompareOperator.EQ, "schedule");
        existing.add (new Schedule () { name = "schedule" });
        assert_cmpstr (Schedule.slug ("", existing), CompareOperator.EQ, "schedule-2");
    });

    Test.run ();
}
