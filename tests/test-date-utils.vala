/*
 * This file is part of focus-timer
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace Tests
{
    public class DateUtilsTest : Tests.TestSuite
    {
        public DateUtilsTest ()
        {
            this.add_test ("get_week_number__iso",
                           this.test_get_week_number__iso);
            this.add_test ("get_week_number__sunday",
                           this.test_get_week_number__sunday);
            this.add_test ("get_week_number__consistency",
                           this.test_get_week_number__consistency);
        }

        private GLib.Date make_date (int year,
                                     int month,
                                     int day)
        {
            var date = GLib.Date ();
            date.set_dmy ((GLib.DateDay) day,
                          (GLib.DateMonth) month,
                          (GLib.DateYear) year);

            return date;
        }

        private void use_locale (string locale)
        {
            var result = Ft.Locale.set_locale (locale);

            if (result == null) {
                GLib.Test.fail ();
                GLib.Test.message ("Locale %s is not available", locale);
            }
        }

        private void assert_week (int  year,
                                  int  month,
                                  int  day,
                                  uint expected_week,
                                  uint expected_year)
        {
            var date = this.make_date (year, month, day);
            GLib.DateYear week_numbering_year;
            var week_number = Ft.DateUtils.get_week_number (
                    date, out week_numbering_year);

            assert_cmpuint (week_number, GLib.CompareOperator.EQ, expected_week);
            assert_cmpuint ((uint) week_numbering_year,
                            GLib.CompareOperator.EQ,
                            expected_year);
        }

        private void assert_week_consistency ()
        {
            var date = this.make_date (2026, 12, 28);
            var first_day_of_week = Ft.Locale.get_first_day_of_week ();
            var offset = (int) date.get_weekday () - (int) first_day_of_week;

            if (offset < 0) {
                offset += 7;
            }

            date.subtract_days ((uint) offset);

            GLib.DateYear week_year;
            var week_number = Ft.DateUtils.get_week_number (date, out week_year);

            assert_cmpuint (week_number, GLib.CompareOperator.GE, 1U);
            assert_cmpuint (week_number, GLib.CompareOperator.LE, 53U);

            for (var day = 0; day < 7; day++)
            {
                GLib.DateYear current_week_year;
                var current_week_number = Ft.DateUtils.get_week_number (
                        date, out current_week_year);

                assert_cmpuint (current_week_number,
                                GLib.CompareOperator.EQ,
                                week_number);
                assert_cmpuint ((uint) current_week_year,
                                GLib.CompareOperator.EQ,
                                (uint) week_year);
                date.add_days (1U);
            }
        }

        public void test_get_week_number__iso ()
        {
            this.use_locale ("pl_PL.UTF-8");

            this.assert_week (2026, 1, 1, 1U, 2026U);
            this.assert_week (2026, 12, 27, 52U, 2026U);
            this.assert_week (2026, 12, 28, 53U, 2026U);
            this.assert_week (2026, 12, 31, 53U, 2026U);
            this.assert_week (2027, 1, 1, 53U, 2026U);
            this.assert_week (2027, 1, 3, 53U, 2026U);
            this.assert_week (2027, 1, 4, 1U, 2027U);
            this.assert_week (2025, 12, 29, 1U, 2026U);
            this.assert_week (2024, 12, 30, 1U, 2025U);
            this.assert_week (2020, 12, 31, 53U, 2020U);
            this.assert_week (2021, 1, 1, 53U, 2020U);

            var date = this.make_date (2026, 12, 28);
            assert_cmpuint (Ft.DateUtils.get_week_number (date, null),
                            GLib.CompareOperator.EQ,
                            date.get_iso8601_week_of_year ());
        }

        public void test_get_week_number__sunday ()
        {
            this.use_locale ("en_US.UTF-8");

            this.assert_week (2026, 1, 1, 1U, 2026U);
            this.assert_week (2025, 12, 28, 1U, 2026U);
            this.assert_week (2025, 12, 27, 52U, 2025U);
            this.assert_week (2026, 12, 27, 1U, 2027U);
            this.assert_week (2027, 1, 2, 1U, 2027U);
            this.assert_week (2027, 1, 3, 2U, 2027U);
        }

        public void test_get_week_number__consistency ()
        {
            this.use_locale ("pl_PL.UTF-8");
            this.assert_week_consistency ();

            this.use_locale ("en_US.UTF-8");
            this.assert_week_consistency ();
        }
    }
}


public static int main (string[] args)
{
    Tests.init (args);

    return Tests.run (
        new Tests.DateUtilsTest ()
    );
}
