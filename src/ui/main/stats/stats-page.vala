/*
 * Copyright (c) 2024 - 2026 focus-timer contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

using GLib;


namespace Ft
{
    public enum StatsCategory
    {
        POMODORO = 0,
        BREAK = 1,
        INTERRUPTION = 2,
        INVALID = -1;

        public static int from_string (string category)
        {
            switch (category)
            {
                case "pomodoro":
                    return POMODORO;

                case "break":
                    return BREAK;

                case "interruption":
                    return INTERRUPTION;

                default:
                    return INVALID;
            }
        }
    }


    /**
     * Base class for stats pages.
     *
     * `StatsPage` is contains charts for a single `date`. `populate()` loads the saved stats,
     * and the base class updates itself while the timer is running.
     */
    public abstract class StatsPage : Adw.Bin
    {
        public GLib.Date date { get; construct; }

        protected Ft.StatsManager   stats_manager;

        private Ft.StatsEntry?      unsaved_entry = null;
        private Ft.StatsEntry?      previous_unsaved_entry = null;
        private int64               applied_duration = 0;
        private ulong               notify_duration_id = 0;
        private bool                live_updates_inhibited = true;
        private uint                version = 0;
        private bool                populating = false;
        private bool                populate_dirty = false;

        construct
        {
            this.stats_manager = new Ft.StatsManager ();
            this.stats_manager.entry_saved.connect (this.on_entry_saved);
            this.stats_manager.entry_deleted.connect (this.on_entry_deleted);
            this.stats_manager.unsaved_entry_changed.connect (this.on_unsaved_entry_changed);
        }

        private void inhibit_live_updates ()
        {
            this.live_updates_inhibited = true;
        }

        private void uninhibit_live_updates ()
        {
            if (!this.live_updates_inhibited) {
                return;
            }

            this.live_updates_inhibited = false;
            this.process_unsaved_entry ();
        }

        /**
         * Fetch saved entries, draw them, then the unsaved entry.
         * A newer call owns the inhibit flag, so a stale fetch returns
         * without drawing or uninhibiting.
         */
        protected async void populate ()
        {
            var version = ++this.version;
            Gom.ResourceGroup? entries = null;

            this.populating = true;
            this.populate_dirty = false;
            this.inhibit_live_updates ();

            for (var retry = 0; retry < 3; retry++)
            {
                entries = yield this.fetch ();

                if (version != this.version) {
                    return;
                }

                if (!this.populate_dirty) {
                    break;
                }
            }

            this.populating = false;

            this.process_entries (entries);
            this.uninhibit_live_updates ();
        }

        private bool should_process_entry_internal (Ft.StatsEntry entry)
        {
            if (Ft.StatsCategory.from_string (entry.category) == Ft.StatsCategory.INVALID) {
                return false;
            }

            return this.should_process_entry (entry);
        }

        private void set_unsaved_entry (Ft.StatsEntry? entry)
        {
            if (entry != null)
            {
                if (!this.should_process_entry_internal (entry)) {
                    return;
                }

                this.unsaved_entry = entry;
                this.applied_duration = entry.duration;
                this.notify_duration_id = entry.notify["duration"].connect (this.on_notify_duration);

                if (this.applied_duration > 0) {
                    this.process_entry (entry, 1);
                }
            }
            else {
                if (this.notify_duration_id != 0 && this.unsaved_entry != null) {
                    this.unsaved_entry.disconnect (this.notify_duration_id);
                }

                this.unsaved_entry = null;
                this.applied_duration = 0;
                this.notify_duration_id = 0;
            }
        }

        /**
         * Chart was rebuilt from saved entries. Draw the previous unsaved
         * entry if it is still waiting for `entry_saved`, then the current one.
         */
        private void process_unsaved_entry ()
        {
            this.set_unsaved_entry (null);

            var previous_entry = this.previous_unsaved_entry;

            if (previous_entry != null &&
                previous_entry.duration > 0 &&
                this.should_process_entry_internal (previous_entry))
            {
                this.process_entry (previous_entry, 1);
            }

            this.set_unsaved_entry (this.stats_manager.unsaved_entry);
        }

        private void process_duration_change (Ft.StatsEntry entry,
                                              int64         from_duration,
                                              int64         to_duration)
        {
            if (from_duration == to_duration) {
                return;
            }

            var diff_entry = entry.copy ();

            if (to_duration > from_duration) {
                diff_entry.time = entry.time + from_duration;
                diff_entry.duration = to_duration - from_duration;
                this.process_entry (diff_entry, 1);
            }
            else {
                diff_entry.time = entry.time + to_duration;
                diff_entry.duration = from_duration - to_duration;
                this.process_entry (diff_entry, -1);
            }
        }

        private bool is_previous_unsaved_entry (Ft.StatsEntry entry)
        {
            var previous_entry = this.previous_unsaved_entry;

            return previous_entry != null &&
                   previous_entry.source_id == entry.source_id &&
                   previous_entry.time == entry.time;
        }

        private void forget_previous_unsaved_entry (Ft.StatsEntry entry)
        {
            if (this.is_previous_unsaved_entry (entry)) {
                this.previous_unsaved_entry = null;
            }
        }

        private void discard_previous_unsaved_entry ()
        {
            var previous_entry = this.previous_unsaved_entry;

            this.previous_unsaved_entry = null;

            if (previous_entry != null && previous_entry.duration > 0) {
                this.process_entry (previous_entry, -1);
            }
        }

        private void on_entry_saved (Ft.StatsEntry entry)
        {
            if (!this.should_process_entry_internal (entry)) {
                return;
            }

            if (this.populating) {
                this.populate_dirty = true;
                this.forget_previous_unsaved_entry (entry);
                return;
            }

            // The open tail is still on the chart when the saved row arrives.
            // Take that tail off before adding the row, or the same time is counted twice.
            if (this.unsaved_entry != null &&
                entry.source_id != 0 &&
                this.unsaved_entry.source_id == entry.source_id &&
                this.unsaved_entry.time == entry.time)
            {
                var applied_duration = this.applied_duration;
                var current_entry = this.unsaved_entry;

                this.set_unsaved_entry (null);

                if (applied_duration > 0 && current_entry != null) {
                    var removed_entry = current_entry.copy ();
                    removed_entry.duration = applied_duration;
                    this.process_entry (removed_entry, -1);
                }
            }
            else if (this.is_previous_unsaved_entry (entry))
            {
                var previous_entry = this.previous_unsaved_entry;

                this.previous_unsaved_entry = null;

                if (previous_entry != null && previous_entry.duration == entry.duration) {
                    return;
                }

                if (previous_entry != null && previous_entry.duration > 0) {
                    this.process_entry (previous_entry, -1);
                }
            }

            this.process_entry (entry, 1);
        }

        private void on_entry_deleted (Ft.StatsEntry entry)
        {
            if (!this.should_process_entry_internal (entry)) {
                return;
            }

            if (this.populating) {
                this.populate_dirty = true;
                this.forget_previous_unsaved_entry (entry);
                return;
            }

            if (this.is_previous_unsaved_entry (entry))
            {
                var previous_entry = this.previous_unsaved_entry;

                this.previous_unsaved_entry = null;

                if (previous_entry != null && previous_entry.duration > 0) {
                    this.process_entry (previous_entry, -1);
                }
            }

            this.process_entry (entry, -1);
        }

        private void on_unsaved_entry_changed (Ft.StatsEntry? unsaved_entry)
        {
            if (this.live_updates_inhibited) {
                return;
            }

            var previous_entry = this.unsaved_entry;
            var applied_duration = this.applied_duration;

            this.set_unsaved_entry (null);

            if (previous_entry != null)
            {
                if (previous_entry.duration > 0 && (unsaved_entry == null ||
                    unsaved_entry.time >= previous_entry.time + previous_entry.duration))
                {
                    if (applied_duration > 0) {
                        var kept_entry = previous_entry.copy ();
                        kept_entry.duration = applied_duration;

                        this.discard_previous_unsaved_entry ();
                        this.previous_unsaved_entry = kept_entry;
                    }
                }
                else if (applied_duration > 0)
                {
                    var removed_entry = previous_entry.copy ();
                    removed_entry.duration = applied_duration;
                    this.process_entry (removed_entry, -1);
                }
            }

            this.set_unsaved_entry (unsaved_entry);
        }

        private void on_notify_duration ()
        {
            if (this.live_updates_inhibited || this.unsaved_entry == null) {
                return;
            }

            var duration = int64.max (this.unsaved_entry.duration, 0);

            this.process_duration_change (this.unsaved_entry, this.applied_duration, duration);
            this.applied_duration = duration;
        }

        protected abstract async Gom.ResourceGroup? fetch ();

        protected abstract bool should_process_entry (Ft.StatsEntry entry);

        protected abstract void process_entries (Gom.ResourceGroup? entries);

        protected abstract void process_entry (Ft.StatsEntry entry, int sign);

        public override void dispose ()
        {
            this.set_unsaved_entry (null);

            if (this.stats_manager != null) {
                this.stats_manager.unsaved_entry_changed.disconnect (
                        this.on_unsaved_entry_changed);
                this.stats_manager.entry_saved.disconnect (this.on_entry_saved);
                this.stats_manager.entry_deleted.disconnect (this.on_entry_deleted);
            }

            this.previous_unsaved_entry = null;

            base.dispose ();
        }
    }
}
