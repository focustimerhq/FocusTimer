/*
 * Copyright (c) 2025 - 2026 focus-timer contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Authors: Kamil Prusko <kamilprusko@gmail.com>
 */

using GLib;


namespace Ft
{
    /**
     * Class responsible for time-tracking and collecting stats
     */
    [SingleInstance]
    public sealed class StatsManager : GLib.Object
    {
        public const int64 MIDNIGHT_OFFSET = 4 * Ft.Interval.HOUR;  // 4 AM

        private struct Segment
        {
            public int64         timestamp;
            public int64         duration;
            public GLib.DateTime datetime;

            public inline bool is_valid ()
            {
                return Ft.Timestamp.is_defined (this.timestamp) &&
                       this.datetime != null &&
                       this.duration > 0;
            }
        }

        private struct Item
        {
            public string    category;
            public int64     source_id;
            public Segment[] segments;
        }

        public unowned Ft.SessionManager session_manager {
            get {
                return this._session_manager;
            }
            construct {
                this._session_manager = value;
                this._session_manager.time_block_saved.connect (this.on_time_block_saved);
                this._session_manager.gap_saved.connect (this.on_gap_saved);
                this._session_manager.advanced.connect (this.on_advanced);
            }
        }

        /**
         * The single open segment of the current time-block.
         * Replaced when the segment changes; `duration` is updated while it is the same segment.
         */
         public Ft.StatsEntry? unsaved_entry {
            get {
                return this._unsaved_entry;
            }
        }

        private Ft.SessionManager?      _session_manager = null;
        private Ft.StatsEntry?          _unsaved_entry = null;
        private Ft.TimezoneHistory?     timezone_history = null;
        private Ft.Timer?               timer = null;
        private Ft.AsyncQueue<Item?>    queue = null;
        private bool                    is_processing = false;
        private Ft.AsyncCallback[]      flush_callbacks;
        private int64                   next_split = Ft.Timestamp.UNDEFINED;
        private int64                   last_elasped_minutes = Ft.Timestamp.UNDEFINED;

        construct
        {
            this.timezone_history = new Ft.TimezoneHistory ();
            this.queue            = new Ft.AsyncQueue<Item?> ();
            this.flush_callbacks  = {};
            this.timer            = Ft.Timer.get_default ();

            if (this.timer != null) {
                this.timer.state_changed.connect (this.on_timer_state_changed);
                this.timer.tick.connect (this.on_timer_tick);
            }
        }

        public StatsManager ()
        {
            GLib.Object (
                session_manager: Ft.SessionManager.get_default ()
            );
        }

        private GLib.DateTime? transform_timestamp (int64 timestamp)
        {
            var timezone = this.timezone_history.search (timestamp);

            if (timezone == null) {
                GLib.warning ("Did not find timezone for timestamp %s", timestamp.to_string ());
            }

            return Ft.Timestamp.to_datetime (timestamp, timezone);
        }

        private void transform_datetime (GLib.DateTime datetime,
                                         out GLib.Date date,
                                         out int64     offset)
        {
            date = GLib.Date ();
            date.set_dmy ((GLib.DateDay) datetime.get_day_of_month (),
                          (GLib.DateMonth) datetime.get_month (),
                          (GLib.DateYear) datetime.get_year ());

            offset = datetime.get_hour () * Ft.Interval.HOUR +
                     datetime.get_minute () * Ft.Interval.MINUTE +
                     datetime.get_second () * Ft.Interval.SECOND +
                     datetime.get_microsecond ();

            // Adjust for virtual midnight
            if (offset < MIDNIGHT_OFFSET) {
                date.subtract_days (1U);
                offset += 24 * Ft.Interval.HOUR;
            }
        }

        private string? transform_state (Ft.State state)
        {
            switch (state)
            {
                case Ft.State.POMODORO:
                    return "pomodoro";

                case Ft.State.BREAK:
                case Ft.State.SHORT_BREAK:
                case Ft.State.LONG_BREAK:
                    return "break";

                default:
                    return null;
            }
        }

        /**
         * Find timestamps where an entry should be divided: midnights, time-zone changes, etc.
         * `timestamp` is returned as the first split.
         */
        private Segment[] split (int64 timestamp,
                                 int64 duration)
        {
            Segment[] segments = {};

            if (Ft.Timestamp.is_undefined (timestamp) || duration <= 0) {
                return segments;
            }

            this.timezone_history.scan (
                timestamp,
                timestamp + duration,
                (start_time, end_time, timezone) => {
                    var datetime = this.transform_timestamp (start_time);

                    if (datetime == null) {
                        GLib.warning ("Failed to convert timestamp %s", start_time.to_string ());
                        return;
                    }

                    segments += Segment () {
                        timestamp = start_time,
                        duration  = 0,
                        datetime  = datetime
                    };

                    var midnight = new GLib.DateTime (
                            timezone,
                            datetime.get_year (),
                            datetime.get_month (),
                            datetime.get_day_of_month (),
                            0,
                            0,
                            0);
                    midnight = midnight.add_seconds (
                            Ft.Timestamp.to_seconds (MIDNIGHT_OFFSET));

                    while (true)
                    {
                        var midnight_timestamp = Ft.Timestamp.from_datetime (midnight);

                        if (midnight_timestamp > end_time) {
                            break;
                        }

                        if (midnight_timestamp < start_time) {
                            midnight = midnight.add_days (1);
                            continue;
                        }

                        segments += Segment () {
                            timestamp = midnight_timestamp,
                            duration  = 0,
                            datetime  = midnight
                        };
                        midnight = midnight.add_days (1);
                    }
                });

            for (var index = 0; index < segments.length - 1; index++) {
                segments[index].duration = segments[index + 1].timestamp -
                                           segments[index].timestamp;
            }

            if (segments.length > 0) {
                segments[segments.length - 1].duration = timestamp + duration -
                                                         segments[segments.length - 1].timestamp;
            }

            return segments;
        }

        /**
         * Convenience method to ensure entries are saved in database.
         *
         * It's intended for testing `StatsManager` alone. If a `SessionManager` is used,
         * the session manager is responsible for saving time-block/gap entries.
         */
        private void try_save_time_block (Ft.TimeBlock time_block)
        {
            if (!Ft.is_test () || time_block.session == null) {
                return;
            }

            if (this._session_manager.current_session != null) {
                return;
            }

            try {
                var session_entry = time_block.session.create_or_update_entry ();
                session_entry?.save_sync ();

                var time_block_entry = time_block.create_or_update_entry ();
                time_block_entry?.save_sync ();
            }
            catch (GLib.Error error) {
                GLib.critical ("Error saving time-block: %s", error.message);
            }

            time_block.foreach_gap (
                (gap) => {
                    var gap_entry = gap.create_or_update_entry ();

                    if (gap_entry != null)
                    {
                        try {
                            gap_entry.save_sync ();
                        }
                        catch (GLib.Error error) {
                            GLib.critical ("Error saving gap: %s", error.message);
                        }
                    }
                });
        }

        private async Gom.ResourceGroup fetch_entries (Gom.Repository repository,
                                                       string         category,
                                                       int64          timestamp,
                                                       int64          source_id) throws GLib.Error
        {
            Gom.Filter filter;

            var category_value = GLib.Value (typeof (string));
            category_value.set_string (category);

            var category_filter = new Gom.Filter.eq (
                    typeof (Ft.StatsEntry),
                    "category",
                    category_value);

            if (source_id != 0)
            {
                var source_id_value = GLib.Value (typeof (int64));
                source_id_value.set_int64 (source_id);

                var source_id_filter = new Gom.Filter.eq (
                        typeof (Ft.StatsEntry),
                        "source-id",
                        source_id_value);

                filter = new Gom.Filter.and (category_filter, source_id_filter);
            }
            else {
                var time_value = GLib.Value (typeof (int64));
                time_value.set_int64 (timestamp);

                var time_filter = new Gom.Filter.eq (
                        typeof (Ft.StatsEntry),
                        "time",
                        time_value);

                filter = new Gom.Filter.and (category_filter, time_filter);
            }

            var sorting = (Gom.Sorting) GLib.Object.@new (typeof (Gom.Sorting));
            sorting.add (typeof (Ft.StatsEntry), "time", Gom.SortingMode.ASCENDING);

            return yield repository.find_sorted_async (typeof (Ft.StatsEntry),
                                                       filter,
                                                       sorting);
        }

        private async void process_item (Item item) throws GLib.Error
        {
            var category  = item.category;
            var source_id = item.source_id;
            var segments  = item.segments;

            var repository = Ft.Database.get_repository ();

            var timestamp = segments.length > 0 ? segments[0].timestamp : 0;

            if (segments.length == 0 && source_id == 0) {
                return;
            }

            var entries = yield this.fetch_entries (repository,
                                                    category,
                                                    timestamp,
                                                    source_id);
            var entry_index = 0;

            var to_save = (Gom.ResourceGroup) GLib.Object.@new (
                    typeof (Gom.ResourceGroup),
                    repository: repository,
                    resource_type: typeof (Ft.StatsEntry),
                    is_writable: true);
            var to_save_count = 0;
            var to_delete = (Gom.ResourceGroup) GLib.Object.@new (
                    typeof (Gom.ResourceGroup),
                    repository: repository,
                    resource_type: typeof (Ft.StatsEntry),
                    is_writable: true);
            var to_delete_count = 0;

            Ft.StatsEntry[] saved_entries = {};
            Ft.StatsEntry[] deleted_entries = {};

            if (entries.count > 0) {
                yield entries.fetch_async (0U, entries.count);
            }

            foreach (var segment in segments)
            {
                Ft.StatsEntry entry;
                GLib.Date     date;
                int64         offset;

                if (!segment.is_valid ()) {
                    continue;
                }

                if (entry_index < entries.count)
                {
                    entry = (Ft.StatsEntry?) entries.get_index (entry_index);
                    entry_index++;

                    if (entry.time == segment.timestamp &&
                        entry.duration == segment.duration)
                    {
                        continue;
                    }

                    deleted_entries += entry.copy ();

                    // TODO: test if editing entries work OK
                }
                else {
                    entry = new Ft.StatsEntry ();
                    entry.repository = repository;
                }

                this.transform_datetime (segment.datetime, out date, out offset);

                entry.category = category;
                entry.time = segment.timestamp;
                entry.date = Ft.Database.serialize_date (date);
                entry.offset = offset;
                entry.duration = segment.duration;
                entry.source_id = source_id;

                to_save.append (entry);
                to_save_count++;
                saved_entries += entry;
            }

            to_save.write_sync ();
            // yield to_save.write_async ();  // XXX: should use async

            while (entry_index < entries.count)
            {
                var entry = (Ft.StatsEntry?) entries.get_index (entry_index);
                entry_index++;
                assert (entry != null);

                deleted_entries += entry;
                to_delete.append (entry);
                to_delete_count++;
            }

            if (to_delete != null) {
                yield to_delete.delete_async ();
            }

            foreach (var entry in saved_entries) {
                this.entry_saved (entry);
            }

            foreach (var entry in deleted_entries) {
                this.entry_deleted (entry);
            }
        }

        private async void process_queue ()
        {
            if (this.is_processing) {
                return;
            }

            this.is_processing = true;

            Item? item;

            while ((item = this.queue.pop ()) != null)
            {
                try {
                    yield this.process_item (item);
                }
                catch (GLib.Error error) {
                    GLib.warning ("Error while processing stats item: %s", error.message);
                }
            }

            this.is_processing = false;

            // Resume any waiting `flush()` calls
            foreach (unowned var callback in this.flush_callbacks) {
                callback.func ();
            }

            this.flush_callbacks = {};
        }

        private void track_internal (string          category,
                                     int64           source_id,
                                     owned Segment[] segments)
        {
            if (segments.length == 0 && source_id == 0) {
                return;
            }

            this.queue.push (
                Item () {
                    category  = category,
                    source_id = source_id,
                    segments  = segments
                });

            this.process_queue.begin ();
        }

        public void track (string category,
                           int64  timestamp,
                           int64  duration,
                           int64  source_id = 0)
        {
            if (Ft.Timestamp.is_undefined (timestamp) || duration <= 0) {
                return;
            }

            var segments = this.split (timestamp, duration);

            this.track_internal (category, source_id, segments);
        }

        /**
         * Finds the intersection of two arrays of segments.
         * Returns a new array containing segments that represent overlapping time periods.
         * Assume that both arrays are sorted.
         */
        private Segment[] intersect_segments (owned Segment[] a,
                                              owned Segment[] b)
        {
            Segment[] result = {};

            var b_index  = 0;
            var b_length = b.length;

            // For each segment in array `a`, find intersections with array `b`
            foreach (var segment_a in a)
            {
                var a_start = segment_a.timestamp;
                var a_end   = a_start + segment_a.duration;

                // Skip segments in `b` that end before the current segment in `a` starts
                while (b_index < b_length &&
                       b[b_index].timestamp + b[b_index].duration <= a_start)
                {
                    b_index++;
                }

                // If we've gone through all segments in `b`, we're done
                if (b_index >= b_length) {
                    break;
                }

                // Check for intersections with segments in `b`
                for (var tmp_index = b_index; tmp_index < b_length; tmp_index++)
                {
                    var segment_b = b[tmp_index];
                    var b_start   = segment_b.timestamp;
                    var b_end     = b_start + segment_b.duration;

                    if (b_start >= a_end) {
                        break;
                    }

                    if (a_start < b_end && a_end > b_start)
                    {
                        var intersection_start = int64.max (a_start, b_start);
                        var intersection_end   = int64.min (a_end, b_end);

                        result += Segment () {
                            timestamp = intersection_start,
                            duration  = intersection_end - intersection_start,
                            datetime  = intersection_start == a_start
                                        ? segment_a.datetime : segment_b.datetime
                        };
                    }
                }
            }

            return result;
        }

        private int64 append_closed_gap_segments (Ft.TimeBlock time_block,
                                                  out Segment[] segments)
        {
            var timestamp = time_block.start_time;
            Segment[] tmp = {};

            time_block.foreach_gap (
                (gap) => {
                    if (gap.start_time > timestamp) {
                        tmp += Segment () {
                            timestamp = timestamp,
                            duration  = gap.start_time - timestamp,
                            datetime  = this.transform_timestamp (timestamp)
                        };
                    }

                    timestamp = gap.end_time;
                });

            segments = tmp;

            return timestamp;
        }

        private Ft.StatsEntry[] create_entries (string    category,
                                                int64     source_id,
                                                Segment[] segments)
        {
            Ft.StatsEntry[] entries = {};

            foreach (var segment in segments)
            {
                if (!segment.is_valid ()) {
                    continue;
                }

                GLib.Date date;
                int64     offset;

                this.transform_datetime (segment.datetime, out date, out offset);

                var entry = new Ft.StatsEntry ();
                entry.category  = category;
                entry.time      = segment.timestamp;
                entry.date      = Ft.Database.serialize_date (date);
                entry.offset    = offset;
                entry.duration  = segment.duration;
                entry.source_id = source_id;

                entries += entry;
            }

            return entries;
        }

        /**
         * Closed segments are persisted. While the block is in progress, the
         * piece that contains `now` stays open.
         */
        private void collect_segments (Ft.TimeBlock time_block,
                                       int64        now,
                                       out Segment[] closed,
                                       out bool     has_open,
                                       out Segment  open_segment)
        {
            closed = {};
            has_open = false;
            open_segment = Segment ();

            Segment[] segments = {};
            var tail_start = this.append_closed_gap_segments (time_block, out segments);
            var in_progress = time_block.get_status () == Ft.TimeBlockStatus.IN_PROGRESS;
            var tail_end = now;

            if (Ft.Timestamp.is_defined (time_block.end_time)) {
                tail_end = int64.min (tail_end, time_block.end_time);
            }

            if (!in_progress)
            {
                if (Ft.Timestamp.is_defined (time_block.end_time) &&
                    Ft.Timestamp.is_defined (tail_start) &&
                    time_block.end_time > tail_start)
                {
                    segments += Segment () {
                        timestamp = tail_start,
                        duration  = time_block.end_time - tail_start,
                        datetime  = this.transform_timestamp (tail_start)
                    };
                }
            }
            else if (Ft.Timestamp.is_defined (tail_start) && tail_end > tail_start)
            {
                segments += Segment () {
                    timestamp = tail_start,
                    duration  = tail_end - tail_start,
                    datetime  = this.transform_timestamp (tail_start)
                };
            }

            if (Ft.Timestamp.is_defined (time_block.start_time) &&
                time_block.duration > 0)
            {
                segments = this.intersect_segments (
                        segments,
                        this.split (time_block.start_time, time_block.duration));
            }

            if (!in_progress ||
                Ft.Timestamp.is_undefined (tail_start) ||
                tail_end <= tail_start)
            {
                closed = segments;
                return;
            }

            var boundary = false;
            var last_valid = -1;

            for (var index = 0; index < segments.length; index++)
            {
                if (segments[index].timestamp == tail_end) {
                    boundary = true;
                }

                if (segments[index].is_valid ()) {
                    last_valid = index;
                }
            }

            Segment[] result = {};

            for (var index = 0; index < segments.length; index++)
            {
                if (!segments[index].is_valid ()) {
                    continue;
                }

                var end = segments[index].timestamp + segments[index].duration;
                var is_open = !boundary &&
                              index == last_valid &&
                              segments[index].timestamp < tail_end &&
                              end == tail_end;

                if (is_open)
                {
                    has_open = true;
                    open_segment = segments[index];
                    open_segment.duration = tail_end - open_segment.timestamp;
                }
                else {
                    result += segments[index];
                }
            }

            closed = result;
        }

        private int64 get_next_split_after (int64 timestamp)
        {
            var horizon = 48 * Ft.Interval.HOUR;
            var segments = this.split (timestamp, horizon);

            foreach (var segment in segments)
            {
                if (segment.timestamp > timestamp) {
                    return segment.timestamp;
                }
            }

            return timestamp + horizon;
        }

        private void set_unsaved_entry (Ft.StatsEntry? entry)
        {
            if (entry != null &&
                this._unsaved_entry != null &&
                entry.time == this._unsaved_entry.time &&
                entry.source_id == this._unsaved_entry.source_id &&
                entry.category == this._unsaved_entry.category)
            {
                if (this._unsaved_entry.duration != entry.duration) {
                    this._unsaved_entry.duration = entry.duration;
                }

                this.next_split = this.get_next_split_after (this._unsaved_entry.time);
                return;
            }

            if (entry == null && this._unsaved_entry == null) {
                return;
            }

            this._unsaved_entry = entry;
            this.last_elasped_minutes = Ft.Timestamp.UNDEFINED;
            this.next_split = entry != null
                    ? this.get_next_split_after (entry.time)
                    : Ft.Timestamp.UNDEFINED;
            this.unsaved_entry_changed (entry);
        }

        private void update_unsaved_entry (Ft.TimeBlock time_block,
                                           Segment[]    closed,
                                           bool         has_open,
                                           Segment      open_segment)
        {
            unowned var current_time_block = this._session_manager.current_time_block;

            if (current_time_block != null && time_block != current_time_block) {
                return;
            }

            unowned var time_block_entry = time_block.entry;
            var source_id = time_block_entry != null ? time_block_entry.id : 0;

            if (this._unsaved_entry != null &&
                source_id != 0 &&
                this._unsaved_entry.source_id == source_id)
            {
                var matched = false;

                foreach (var segment in closed)
                {
                    if (segment.timestamp != this._unsaved_entry.time) {
                        continue;
                    }

                    matched = true;

                    if (this._unsaved_entry.duration != segment.duration) {
                        this._unsaved_entry.duration = segment.duration;
                    }

                    break;
                }

                if (!matched &&
                    (!has_open || open_segment.timestamp != this._unsaved_entry.time) &&
                    this._unsaved_entry.duration != 0)
                {
                    this._unsaved_entry.duration = 0;
                }
            }

            Ft.StatsEntry? entry = null;

            if (has_open && open_segment.is_valid ())
            {
                var category = this.transform_state (time_block.state);

                if (category != null)
                {
                    Segment[] open_segments = {};
                    open_segments += open_segment;

                    var entries = this.create_entries (category, source_id, open_segments);

                    if (entries.length > 0) {
                        entry = entries[0];
                    }
                }
            }

            this.set_unsaved_entry (entry);
        }

        private void track_time_block_full (Ft.TimeBlock time_block,
                                            int64        now,
                                            bool         update_unsaved)
        {
            this.try_save_time_block (time_block);

            if (time_block.get_status () == Ft.TimeBlockStatus.SCHEDULED) {
                return;
            }

            var category = this.transform_state (time_block.state);
            unowned var time_block_entry = time_block.entry;

            if (category == null)
            {
                GLib.warning ("Skip tracking %s: Missing category.",
                              time_block.state.to_string ());
                return;
            }

            if (time_block_entry == null || time_block_entry.id == 0)
            {
                // The next block is often tracked before its row is saved.
                // The open tail still has to move off the block that just ended,
                // or the saved row is added on top of that tail.
                if (update_unsaved)
                {
                    Segment[] closed;
                    bool      has_open;
                    Segment   open_segment;

                    this.collect_segments (time_block,
                                           now,
                                           out closed,
                                           out has_open,
                                           out open_segment);
                    this.update_unsaved_entry (time_block, closed, has_open, open_segment);
                }
                else {
                    GLib.warning ("Skip tracking %s: Missing source entry.",
                                  time_block.state.to_string ());
                }

                return;
            }

            Segment[] closed;
            bool      has_open;
            Segment   open_segment;

            this.collect_segments (time_block,
                                   now,
                                   out closed,
                                   out has_open,
                                   out open_segment);
            this.track_internal (category, time_block_entry.id, closed);

            if (update_unsaved) {
                this.update_unsaved_entry (time_block, closed, has_open, open_segment);
            }
        }

        public void track_time_block (Ft.TimeBlock time_block,
                                      int64        now = Ft.Timestamp.UNDEFINED)
        {
            Ft.ensure_timestamp (ref now);

            var current_time_block = this._session_manager.current_time_block;
            var update_unsaved = current_time_block == null || time_block == current_time_block;

            this.track_time_block_full (time_block, now, update_unsaved);
        }

        public void track_gap (Ft.Gap gap)
        {
            this.try_save_time_block (gap.time_block);

            unowned var gap_entry = gap.entry;

            if (gap_entry == null) {
                GLib.warning ("Skipping tracking gap. Missing source entry.");
                return;
            }

            if (Ft.Timestamp.is_undefined (gap.end_time) ||
                gap.time_block.get_status () == Ft.TimeBlockStatus.SCHEDULED)
            {
                return;
            }

            if (gap.has_flag (Ft.GapFlags.INTERRUPTION))
            {
                this.track ("interruption",
                            gap.start_time,
                            gap.duration,
                            gap_entry.id);
            }
        }

        public async void flush ()
        {
            yield this.queue.wait ();

            if (this.is_processing) {
                this.flush_callbacks += new Ft.AsyncCallback (this.flush.callback);
                yield;
            }
        }

        public GLib.DateTime get_midnight (GLib.Date date)
        {
            var timezone = this.timezone_history.search_by_date (
                    date,
                    Ft.StatsManager.MIDNIGHT_OFFSET);

            if (timezone == null) {
                timezone = new GLib.TimeZone.local ();
            }

            var midnight_hour = (int) (
                    Ft.StatsManager.MIDNIGHT_OFFSET / Ft.Interval.HOUR);
            var midnight = new GLib.DateTime (
                    timezone,
                    date.get_year (),
                    date.get_month (),
                    date.get_day (),
                    midnight_hour,
                    0,
                    0);

            return midnight;
        }

        /**
         * Return todays date adjusted for virtual midnight.
         */
        public GLib.Date get_today ()
        {
            var datetime = this.transform_timestamp (Ft.Timestamp.from_now ());
            var today    = GLib.Date ();

            this.transform_datetime (datetime, out today, null);

            return today;
        }

        private void on_time_block_saved (Ft.TimeBlock      time_block,
                                          Ft.TimeBlockEntry time_block_entry)
        {
            this.track_time_block (time_block);
        }

        private void on_gap_saved (Ft.Gap      gap,
                                   Ft.GapEntry gap_entry)
        {
            this.track_gap (gap);
        }

        private void on_advanced (Ft.Session?   current_session,
                                  Ft.TimeBlock? current_time_block,
                                  Ft.Session?   previous_session,
                                  Ft.TimeBlock? previous_time_block)
        {
            var timestamp = this.timer != null
                    ? this.timer.get_last_state_changed_time ()
                    : Ft.Timestamp.UNDEFINED;

            if (previous_time_block != null &&
                previous_time_block != current_time_block)
            {
                this.track_time_block (previous_time_block, timestamp);
            }

            if (current_time_block != null) {
                this.track_time_block (current_time_block, timestamp);
            }
        }

        private void on_timer_state_changed (Ft.TimerState current_state,
                                             Ft.TimerState previous_state)
        {
            var time_block = this._session_manager.current_time_block;

            if (time_block == null) {
                this.set_unsaved_entry (null);
                return;
            }

            // `SessionManager` rewrites the block from `resolve_state` before this signal.
            this.track_time_block (time_block, this.timer.get_last_state_changed_time ());
        }

        private void on_timer_tick (int64 timestamp)
        {
            var time_block = this._session_manager.current_time_block;

            if (time_block == null ||
                time_block.get_status () != Ft.TimeBlockStatus.IN_PROGRESS ||
                this.timer == null ||
                !this.timer.is_running ())
            {
                return;
            }

            if (this._unsaved_entry == null ||
                Ft.Timestamp.is_undefined (this.next_split) ||
                timestamp >= this.next_split)
            {
                this.track_time_block (time_block, timestamp);
                return;
            }

            var elapsed_minutes = this.timer.calculate_elapsed (timestamp) / Ft.Interval.MINUTE;

            if (elapsed_minutes == this.last_elasped_minutes) {
                return;
            }

            this.last_elasped_minutes = elapsed_minutes;

            var duration = timestamp - this._unsaved_entry.time;

            if (duration > 0 && this._unsaved_entry.duration != duration) {
                this._unsaved_entry.duration = duration;
            }
        }

        public signal void entry_saved (Ft.StatsEntry entry);

        public signal void entry_deleted (Ft.StatsEntry entry);

        public signal void unsaved_entry_changed (Ft.StatsEntry? entry);

        public override void dispose ()
        {
            if (this.timer != null)
            {
                this.timer.state_changed.disconnect (this.on_timer_state_changed);
                this.timer.tick.disconnect (this.on_timer_tick);
                this.timer = null;
            }

            if (this._session_manager != null)
            {
                this._session_manager.time_block_saved.disconnect (this.on_time_block_saved);
                this._session_manager.gap_saved.disconnect (this.on_gap_saved);
                this._session_manager.advanced.disconnect (this.on_advanced);
                this._session_manager = null;
            }

            this.timezone_history = null;
            this.queue = null;
            this.flush_callbacks = {};

            base.dispose ();
        }
    }
}
