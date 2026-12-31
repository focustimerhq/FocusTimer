/*
 * Copyright (c) 2024-2025 focus-timer contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Authors: Kamil Prusko <kamilprusko@gmail.com>
 */

namespace Ft
{
    public delegate void Callback ();
    public delegate void IdleCallback (int64 idle_time);


    // Some desktops expose input inactivity even when idle notifications are inhibited.
    public interface InputIdleProvider : Ft.IdleMonitorProvider
    {
        public abstract int64 get_idle_time () throws GLib.Error;
    }


    public interface IdleMonitorProvider : Ft.Provider
    {
        public abstract bool can_ignore_inhibitors { get; }

        /**
         * Register an idle watch with the session idle monitor.
         *
         * Fires `became_idle` after `timeout` microseconds without user activity.
         *
         * When `monotonic_time` is defined, idle time is counted from from the given timestamp.
         *
         * When `ignore_inhibitors` is `true`, the watch reacts to real user input (not supported
         * by all providers).
         */
        public abstract uint32 add_idle_watch (int64 timeout, bool ignore_inhibitors, int64 monotonic_time) throws GLib.Error;

        /**
         * Reschedule an idle watch. It ensures that it'll not fire before `timeout` passes
         * counting from the current time.
         */
        public abstract uint32 reset_idle_watch (uint32 id, int64 monotonic_time) throws GLib.Error;

        public abstract void remove_idle_watch (uint32 id) throws GLib.Error;

        public abstract void add_active_watch () throws GLib.Error;
        public abstract void remove_active_watch () throws GLib.Error;

        public signal void became_idle (uint32 id);
        public signal void became_active ();

        /**
         * Convert an idle interval anchored at `reference_time` into one relative to the
         * user's last activity.
         */
        public static int64 calculate_absolute_timeout (int64 relative_timeout,
                                                        int64 idle_time,
                                                        int64 reference_time)
                                                        requires (Ft.Timestamp.is_defined (reference_time))
        {
            if (idle_time == 0) {
                return relative_timeout;
            }

            var last_active_time = GLib.get_monotonic_time () - idle_time;
            var absolute_timeout = relative_timeout + reference_time - last_active_time;

            return absolute_timeout > 0
                    ? absolute_timeout
                    : relative_timeout;
        }
    }


    // TODO: should be defined in tests
    public class DummyIdleMonitorProvider : Ft.Provider, Ft.IdleMonitorProvider, Ft.InputIdleProvider
    {
        private uint32 next_id = 1;
        private GLib.HashTable<uint, int64?> timeouts = new GLib.HashTable<uint, int64?> (
                GLib.direct_hash, GLib.direct_equal);

        public bool native_input_watches = false;
        public int64 idle_time = 0;

        public bool can_ignore_inhibitors {
            get {
                return this.native_input_watches;
            }
        }

        public override async void initialize (GLib.Cancellable? cancellable) throws GLib.Error
        {
            this.available = true;
            this.enabled = true;  // HACK: This is to skip the need for a main loop in tests
        }

        public override async void uninitialize () throws GLib.Error
        {
            this.available = false;
        }

        public override async void enable (GLib.Cancellable? cancellable) throws GLib.Error
        {
        }

        public override async void disable () throws GLib.Error
        {
        }

        public int64 get_idle_time () throws GLib.Error
        {
            return this.idle_time;
        }

        public uint32 add_idle_watch (int64 timeout,
                                      bool  ignore_inhibitors,
                                      int64 monotonic_time) throws GLib.Error
        {
            var id = this.next_id++;
            this.timeouts.insert (id, timeout);
            return id;
        }

        public uint32 reset_idle_watch (uint32 id,
                                        int64 monotonic_time) throws GLib.Error
        {
            return id;
        }

        public void add_active_watch () throws GLib.Error
        {
        }

        public void remove_idle_watch (uint32 id) throws GLib.Error
        {
            this.timeouts.remove (id);
        }

        public void simulate_idle (int64 timeout)
        {
            // Callbacks can remove their own watches.
            foreach (var id in this.timeouts.get_keys ()) {
                var interval = this.timeouts.lookup (id);
                if (interval != null && interval == timeout) {
                    this.became_idle (id);
                }
            }
        }

        public void remove_active_watch () throws GLib.Error
        {
        }
    }


    [SingleInstance]
    public class IdleMonitor : Ft.ProvidedObject<Ft.IdleMonitorProvider>
    {
        private static uint next_watch_id = 1U;

        [Compact]
        private class Watch
        {
            public uint                            id = 0U;
            public uint32                          external_id = 0U;
            public int64                           timeout = 0;
            public int64                           reference_time = Ft.Timestamp.UNDEFINED;
            public bool                            ignore_inhibitors = false;
            public Ft.IdleCallback?                idle_callback = null;
            public Ft.Callback?                    active_callback = null;
            public Ft.InputIdleProvider?           input_provider = null;
            public bool                            invalid = false;
            public uint                            check_id = 0;
            public int64                           last_fired = Ft.Timestamp.UNDEFINED;

            public void start (Ft.IdleMonitorProvider provider) throws GLib.Error
            {
                this.cancel_check ();
                if (this.ignore_inhibitors && !provider.can_ignore_inhibitors && provider is Ft.InputIdleProvider) {
                    this.input_provider = (Ft.InputIdleProvider) provider;
                    var elapsed = GLib.get_monotonic_time () - this.reference_time;
                    this.schedule_check (this.timeout - elapsed);
                    return;
                }

                this.external_id = provider.add_idle_watch (this.timeout,
                                                            this.ignore_inhibitors && provider.can_ignore_inhibitors,
                                                            this.reference_time);
            }

            public void cancel_check ()
            {
                this.input_provider = null;
                if (this.check_id != 0) {
                    GLib.Source.remove (this.check_id);
                    this.check_id = 0;
                }
            }

            private void schedule_check (int64 delay)
            {
                var milliseconds = uint.max (1, Ft.Timestamp.to_milliseconds_uint (delay));
                this.check_id = GLib.Timeout.add (milliseconds, this.check_input_idle);
            }

            private bool check_input_idle ()
            {
                this.check_id = 0;
                int64 idle_time;
                try {
                    idle_time = this.input_provider.get_idle_time ();
                }
                catch (GLib.Error error) {
                    GLib.debug ("Unable to read input idle time: %s", error.message);
                    this.schedule_check (Ft.Interval.SECOND);
                    return GLib.Source.REMOVE;
                }

                // Check again at the earliest possible deadline, including after new input.
                var now = GLib.get_monotonic_time ();
                var last_input = int64.max (now - idle_time, this.reference_time);
                var remaining = this.timeout - (now - last_input);
                this.schedule_check (remaining > 0 ? remaining : this.timeout);
                if (remaining <= 0 && (Ft.Timestamp.is_undefined (this.last_fired) || last_input > this.last_fired)) {
                    this.last_fired = now;
                    this.idle_callback (now - last_input);
                }
                return GLib.Source.REMOVE;
            }

            ~Watch ()
            {
                this.cancel_check ();
                this.idle_callback = null;
                this.active_callback = null;
            }
        }

        private GLib.HashTable<int64?, Watch> watches = null;

        private void on_became_idle (uint32 id)
        {
            // We don't expect idle watch to be called often, so linear scan is good enough.
            unowned Watch? watch = this.watches.find (
                (_id, watch) => {
                    return watch.external_id == id;
                });

            if (watch != null && !watch.invalid) {
                watch.idle_callback (watch.timeout);
            }
        }

        private void on_became_active ()
        {
            var monotonic_time = GLib.get_monotonic_time ();

            (unowned Watch)[] watches_to_trigger = new Watch[0];

            this.watches.@foreach (
                (id, watch) => {
                    if (watch.invalid) {
                        return;
                    }

                    if (watch.active_callback != null) {
                        watches_to_trigger += watch;
                    }

                    if (watch.idle_callback != null && watch.external_id != 0) {
                        try {
                            // Let the provider decide whether internally it needs a reset.
                            watch.external_id = this.provider.reset_idle_watch (watch.external_id, monotonic_time);
                        }
                        catch (GLib.Error error) {
                            GLib.warning ("Unable to reset an idle watch: %s", error.message);
                            return;
                        }
                    }
                });

            for (var index = 0; index < watches_to_trigger.length; index++)
            {
                unowned Watch watch = watches_to_trigger[index];
                watch.active_callback ();
                watch.invalid = true;
            }

            this.watches.foreach_remove (
                (id, watch) => {
                    return watch.invalid && watch.active_callback != null;
                });
        }

        protected override void initialize ()
        {
            // Initialize here rather than in `construct` block, as base `construct` runs first
            // and may trigger `provider_enabled()` which accesses `watches`.
            this.watches = new GLib.HashTable<int64?, Watch> (GLib.int64_hash, GLib.int64_equal);
        }

        protected override void setup_providers ()
        {
            if (Ft.is_test ()) {
                this.providers.add (new Ft.DummyIdleMonitorProvider (), Ft.Priority.HIGH);
            }
        }

        protected override void provider_enabled (Ft.IdleMonitorProvider provider)
        {
            provider.became_idle.connect (this.on_became_idle);
            provider.became_active.connect (this.on_became_active);

            // Recreate watches with the new provider.
            this.watches.@foreach (
                (id, watch) => {
                    if (watch.idle_callback != null && watch.external_id == 0)
                    {
                        try {
                            watch.start (provider);
                        }
                        catch (GLib.Error error) {
                            GLib.warning ("Error while adding idle watch: %s", error.message);
                        }
                    }

                    if (watch.active_callback != null)
                    {
                        try {
                            provider.add_active_watch ();
                        }
                        catch (GLib.Error error) {
                            GLib.warning ("Error while adding active watch: %s", error.message);
                        }
                     }
                });
        }

        protected override void provider_disabled (Ft.IdleMonitorProvider provider)
        {
            provider.became_idle.disconnect (this.on_became_idle);
            provider.became_active.disconnect (this.on_became_active);

            this.watches.@foreach (
                (id, watch) => {
                    watch.cancel_check ();
                    try {
                        if (watch.external_id != 0) {
                            provider.remove_idle_watch (watch.external_id);
                        }
                    }
                    catch (GLib.Error error) {
                        GLib.warning ("Error while removing idle watch: %s", error.message);
                    }

                    watch.external_id = 0;
                });
        }

        /**
         * Register an idle watch.
         *
         * `reference_time` specifies whether idle-time should be detected from this point of time,
         * otherwise the callback will be called counting from the time of users last activity.
         */
        public uint add_idle_watch (int64                 timeout,
                                    bool                  ignore_inhibitors,
                                    owned Ft.IdleCallback callback,
                                    int64                 monotonic_time = Ft.Timestamp.UNDEFINED)
        {
            if (timeout == 0) {
                return 0;
            }

            var watch_id = Ft.IdleMonitor.next_watch_id;
            Ft.IdleMonitor.next_watch_id++;

            var watch = new Watch ();
            watch.id = watch_id;
            watch.timeout = timeout;
            watch.ignore_inhibitors = ignore_inhibitors;
            watch.idle_callback = (owned) callback;
            watch.reference_time = monotonic_time;

            if (this.provider != null && this.provider.enabled)
            {
                try {
                    watch.start (this.provider);
                }
                catch (GLib.Error error) {
                    GLib.warning ("Unable to add an idle watch: %s", error.message);
                }
            }
            else {
                GLib.debug ("Unable to add an idle watch: no provider.");
            }

            this.watches.insert (watch_id, (owned) watch);

            return watch_id;
        }

        /**
         * Trigger callback on first user activity counting from now.
         */
        public uint add_active_watch (owned Ft.Callback callback,
                                      int64             monotonic_time = Ft.Timestamp.UNDEFINED)
        {
            var watch_id = Ft.IdleMonitor.next_watch_id;
            Ft.IdleMonitor.next_watch_id++;

            var watch = new Watch ();
            watch.id = watch_id;
            watch.active_callback = (owned) callback;
            watch.reference_time = monotonic_time;

            if (this.provider != null && this.provider.enabled)
            {
                try {
                    this.provider.add_active_watch ();
                }
                catch (GLib.Error error) {
                    GLib.warning ("Unable to add an active watch: %s", error.message);
                }
            }
            else {
                GLib.debug ("Unable to add an active watch: no provider.");
            }

            this.watches.insert (watch_id, (owned) watch);

            return watch_id;
        }

        public void remove_watch (uint id)
        {
            unowned Watch? watch = this.watches.lookup (id);

            if (watch == null) {
                return;
            }

            if (this.provider == null)
            {
                this.watches.remove (id);
                return;
            }

            try {
                if (watch.idle_callback != null && watch.external_id != 0) {
                    this.provider.remove_idle_watch (watch.external_id);
                }

                if (watch.active_callback != null) {
                    this.provider.remove_active_watch ();
                }

                this.watches.remove (id);
            }
            catch (GLib.Error error) {
                GLib.debug ("Error while removing watch: %s", error.message);
                watch.invalid = true;
            }
        }

        public override void dispose ()
        {
            base.dispose ();

            // Watches are needed for destroying providers during `base.dispose()`.
            this.watches = null;
        }
    }
}

