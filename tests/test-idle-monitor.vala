/*
 * This file is part of focus-timer
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace Tests
{
    public class IdleMonitorTest : Tests.MainLoopTestSuite
    {
        public IdleMonitorTest ()
        {
            this.add_test ("input_idle__inhibited", this.test_input_idle__inhibited);
            this.add_test ("input_idle__cancelled", this.test_input_idle__cancelled);
        }

        public void test_input_idle__inhibited ()
        {
            var monitor = new Ft.IdleMonitor ();
            var provider = (Ft.DummyIdleMonitorProvider) monitor.provider;
            provider.idle_time = 0;

            var timeout = 5 * Ft.Interval.MILLISECOND;
            var start = GLib.get_monotonic_time ();
            var count = 0;
            uint id = 0;
            id = monitor.add_idle_watch (timeout, true, (idle_time) => {
                count++;
                assert_true (idle_time >= timeout);
                assert_true (idle_time <= GLib.get_monotonic_time () - start);
                if (count == 2) {
                    monitor.remove_watch (id);
                }
                this.quit_main_loop ();
            }, start);

            // Input keeps delaying the deadline even without native notifications.
            assert_false (this.run_main_loop (30));
            provider.idle_time = Ft.Interval.HOUR;
            assert_true (this.run_main_loop ());
            assert_false (this.run_main_loop (30));
            assert_true (count == 1);

            provider.idle_time = timeout;
            assert_true (this.run_main_loop ());
            assert_true (count == 2);
        }

        public void test_input_idle__cancelled ()
        {
            var monitor = new Ft.IdleMonitor ();
            var provider = (Ft.DummyIdleMonitorProvider) monitor.provider;
            provider.idle_time = Ft.Interval.HOUR;

            var timeout = 5 * Ft.Interval.MILLISECOND;
            var id = monitor.add_idle_watch (timeout, true, () => { assert_not_reached (); });
            monitor.remove_watch (id);

            // An ordinary idle watch must still respect inhibitors.
            var calls = 0;
            var ordinary = monitor.add_idle_watch (timeout, false, () => { calls++; });
            assert_false (this.run_main_loop (30));
            assert_true (calls == 0);
            provider.simulate_idle (timeout);
            assert_true (calls == 1);
            monitor.remove_watch (ordinary);
            provider.simulate_idle (timeout);
            assert_true (calls == 1);
        }
    }
}


public static int main (string[] args)
{
    Tests.init (args);

    return Tests.run (
        new Tests.IdleMonitorTest ()
    );
}
