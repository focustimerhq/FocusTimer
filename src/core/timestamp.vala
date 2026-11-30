/*
 * Copyright (c) 2021-2025 focus-timer contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */


// TODO: move to interval.vala
/**
 * Helper functions for handling duration.
 */
namespace Ft.Interval
{
    public const int64 MICROSECOND = 1;
    public const int64 MILLISECOND = 1000;
    public const int64 SECOND      = 1000000;
    public const int64 MINUTE      = 60 * SECOND;
    public const int64 HOUR        = 60 * MINUTE;
    public const int64 DAY         = 24 * HOUR;
    public const int64 MIN         = int64.MIN;
    public const int64 MAX         = int64.MAX;

    public int64 from_value (int   value,
                             int64 unit)
    {
        return unit * value;
    }

    public int64 from_seconds (double seconds)
    {
        return (int64) Math.floor (seconds * (double) Ft.Interval.SECOND);
    }

    public int64 add (int64 interval,
                      int64 other)
    {
        // TODO: use hardware acceleration for handling overflow https://gcc.gnu.org/onlinedocs/gcc/Integer-Overflow-Builtins.html

        if (other > 0) {
            return interval < MAX - other
                ? interval + other
                : MAX;
        }
        else {
            return interval > MIN - other
                ? interval + other
                : MIN;
        }
    }

    public int64 subtract (int64 interval,
                           int64 other)
    {
        return add (interval, -other);
    }


    public int64 round (int64 interval,
                        int64 unit)
    {
        var unit_half = unit / 2;
        var remainder = interval % unit;

        if (remainder > unit_half) {
            return interval - remainder + unit;
        }

        if (remainder < -unit_half) {
            return interval - remainder - unit;
        }

        return interval - remainder;
    }

    public int64 round_seconds (int64 interval)
    {
        return round (interval, Ft.Interval.SECOND);
    }

    public double to_seconds (int64 interval)
    {
        return ((double) interval) / ((double) Ft.Interval.SECOND);
    }

    public string format_short (int64 interval,
                                int64 unit = -1)
    {
        var seconds = (int) (interval / Ft.Interval.SECOND);
        var hours = 0;
        var minutes = 0;
        var show_hours = false;
        var show_minutes = false;
        var result = new GLib.StringBuilder ();

        if (unit == Ft.Interval.HOUR) {
            hours = seconds / 3600;
            show_hours = true;
        }
        else if (unit == Ft.Interval.MINUTE) {
            minutes = seconds / 60;
            show_minutes = true;
        }
        else {
            hours = seconds / 3600;

            if (hours < 0) {
                seconds = seconds.abs ();
            }

            minutes = (seconds % 3600) / 60;
            show_hours = hours != 0;
            show_minutes = minutes != 0 || hours == 0;
        }

        if (show_hours) {
            // translators: Short form for number of hours. Use your language's standard unit abbreviation, but prefer using single character.
            result.append_printf (_("%uh"), hours);
        }

        if (show_hours && show_minutes) {
            result.append ("\u00A0");  // non-breaking space
        }

        if (show_minutes) {
            // translators: Short form for number of minutes. Use your language's standard unit abbreviation, but prefer using single character.
            result.append_printf (_("%um"), minutes);
        }

        return result.str;
    }
}


/**
 * Helper functions for handling time.
 */
namespace Ft.Timestamp
{
    // Special value indicating that timestamp is not set. Assume that timestamps do not go below 0.
    public const int64 UNDEFINED = -1;

    // Value range of a timestamp.
    public const int64 MIN = 0;
    public const int64 MAX = int64.MAX;

    private int64 current_time = UNDEFINED;
    private int64 advance_by = 0;

    public int64 from_now ()
    {
        if (current_time >= 0) {
            var tmp = current_time;
            current_time += advance_by;

            return tmp;
        }

        return GLib.get_real_time ();
    }

    public int64 from_seconds (double seconds)
    {
        return (int64) Math.round (seconds * (double) Ft.Interval.SECOND);
    }

    public int64 from_seconds_uint (uint seconds)
    {
        return (int64) seconds * Ft.Interval.SECOND;
    }

    public int64 from_milliseconds_uint (uint milliseconds)
    {
        return (int64) milliseconds * Ft.Interval.MILLISECOND;
    }

    public int64 from_iso8601 (string text)
    {
        var datetime = new GLib.DateTime.from_iso8601 (text, null);

        return datetime != null
            ? datetime.to_unix () * Ft.Interval.SECOND + datetime.get_microsecond ()
            : Ft.Timestamp.UNDEFINED;
    }

    public int64 from_datetime (GLib.DateTime datetime)
    {
        return datetime.to_unix () * Ft.Interval.SECOND;
    }

    public double to_seconds (int64 timestamp)
    {
        return ((double) timestamp) / ((double) Ft.Interval.SECOND);
    }

    public uint to_seconds_uint (int64 timestamp)
    {
        return (uint) (timestamp / Ft.Interval.SECOND).clamp (0, uint.MAX);
    }

    public uint to_seconds_uint32 (int64 timestamp)
    {
        return (uint32) (timestamp / Ft.Interval.SECOND).clamp (0, uint32.MAX);
    }

    public double to_milliseconds (int64 timestamp)
    {
        return ((double) timestamp) / ((double) Ft.Interval.MILLISECOND);
    }

    public uint to_milliseconds_uint (int64 timestamp)
    {
        return (uint) (timestamp / Ft.Interval.MILLISECOND).clamp (0, uint.MAX);
    }

    public GLib.DateTime? to_datetime (int64          timestamp,
                                       GLib.TimeZone? timezone = null)
    {
        if (is_undefined (timestamp)) {
            return null;
        }

        var datetime = new GLib.DateTime.from_unix_utc (timestamp / Ft.Interval.SECOND);

        return timezone != null
            ? datetime.to_timezone (timezone)
            : datetime.to_local ();
    }

    public string to_iso8601 (int64 timestamp)
    {
        if (timestamp < 0) {
            return "";
        }

        var seconds = timestamp / Ft.Interval.SECOND;
        var microseconds = timestamp % Ft.Interval.SECOND;
        var datetime_string = (new GLib.DateTime.from_unix_utc (seconds)).format_iso8601 ();  // TODO: do we really need UTC, local may be prefferable?

        if (microseconds > 0) {
            datetime_string = datetime_string.splice (-1, -1, microseconds.to_string (@".%06$(int64.FORMAT)"));
        }

        return datetime_string;
    }

    public inline bool is_defined (int64 timestamp)
    {
        return timestamp >= Ft.Timestamp.MIN;
    }

    public inline bool is_undefined (int64 timestamp)
    {
        return timestamp < Ft.Timestamp.MIN;
    }

    public int64 add_interval (int64 timestamp,
                               int64 interval)
    {
        // TODO: use hardware acceleration for handling overflow https://gcc.gnu.org/onlinedocs/gcc/Integer-Overflow-Builtins.html

        if (is_undefined (timestamp)) {
            return UNDEFINED;
        }

        if (interval >= 0) {
            return interval < MAX - timestamp
                ? timestamp + interval
                : MAX;
        }
        else {
            return -interval < MIN + timestamp
                ? timestamp + interval
                : MIN;
        }
    }

    /**
     * Subtract two timestamps. The result is an interval.
     */
    public int64 subtract (int64 timestamp,
                           int64 other)
    {
        // TODO: use hardware acceleration for handling overflow https://gcc.gnu.org/onlinedocs/gcc/Integer-Overflow-Builtins.html

        if (is_undefined (timestamp)) {
            return 0;
        }

        if (is_undefined (other)) {
            return 0;
        }

        return timestamp - other;
    }

    public int64 subtract_interval (int64 timestamp,
                                    int64 interval)
    {
        return add_interval (timestamp, -interval);
    }

    public int64 round (int64 timestamp,
                        int64 unit)
    {
        return is_defined (timestamp)
            ? Ft.Interval.round (timestamp, unit)
            : Ft.Timestamp.UNDEFINED;
    }

    public int64 round_seconds (int64 timestamp)
    {
        return round (timestamp, Ft.Interval.SECOND);
    }

    /*
     * Functions for unit tests
     */

    /**
     * Freeze `Ft.Timestamp.from_now()` to current time. Used in unittests.
     */
    public int64 freeze ()
    {
        if (Ft.Timestamp.is_undefined (current_time)) {
            current_time = Ft.Timestamp.from_now ();
        }

        return current_time;
    }

    /**
     * Freeze `Ft.Timestamp.from_now()` to a given value. Used in unittests.
     */
    public void freeze_to (int64 timestamp)
    {
        current_time = timestamp;
    }

    /**
     * Revert `freeze()` call. Used in unittests.
     */
    public void thaw ()
    {
        current_time = Ft.Timestamp.UNDEFINED;
    }

    public bool is_frozen ()
    {
        return Ft.Timestamp.is_defined (current_time);
    }

    /**
     * Return current time if frozen.
     */
    public int64 peek ()
    {
        return current_time;
    }

    /**
     * Advance frozen time. Used in unittests.
     */
    public int64 advance (int64 interval)
                          requires (interval >= 0)
    {
        if (!is_frozen ()) {
            Ft.Timestamp.freeze ();
        }

        current_time += interval;

        return current_time;
    }

    /**
     * If frozen, make every call `Ft.Timestamp.from_now ()` advance by given interval. Used in unittests.
     */
    public void set_auto_advance (int64 interval)
                                  requires (interval >= 0)
    {
        advance_by = interval;
    }
}
