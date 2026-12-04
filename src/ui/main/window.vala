/*
 * Copyright (c) 2016-2026 focus-timer contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace Ft
{
    public enum WindowSize
    {
        NORMAL = 0,
        COMPACT = 1;

        public static WindowSize from_string (string? name)
        {
            switch (name)
            {
                case "compact":
                    return WindowSize.COMPACT;

                default:
                    return WindowSize.NORMAL;
            }
        }

        public string to_string ()
        {
            switch (this)
            {
                case NORMAL:
                    return "normal";

                case COMPACT:
                    return "compact";

                default:
                    assert_not_reached ();
            }
        }
    }

    public enum WindowView
    {
        DEFAULT = 0,
        TIMER = 1,
        STATS = 2;

        public static WindowView from_string (string? view_name)
        {
            switch (view_name)
            {
                case "timer":
                    return WindowView.TIMER;

                case "stats":
                    return WindowView.STATS;

                default:
                    return WindowView.DEFAULT;
            }
        }

        public string to_string ()
        {
            switch (this)
            {
                case TIMER:
                    return "timer";

                case STATS:
                    return "stats";

                case DEFAULT:
                    return "";

                default:
                    assert_not_reached ();
            }
        }
    }


    [GtkTemplate (ui = "/io/github/focustimerhq/FocusTimer/ui/main/window.ui")]
    public class Window : Adw.ApplicationWindow, Gtk.Buildable
    {
        private const uint TOAST_DISMISS_TIMEOUT = 3;

        [CCode (notify = false)]
        public Ft.WindowSize size {
            get {
                return this._size;
            }
            set {
                if (this._size == value) {
                    return;
                }

                this._size = value;

                this.size_stack.visible_child_name = value.to_string ();
                this.notify_property ("size");
                this.update_size_actions ();
            }
        }

        [CCode (notify = false)]
        public Ft.WindowView view {
            get {
                return this._view;
            }
            set {
                if (this._view == value) {
                    return;
                }

                this._view = value;

                var resolved_view = value;
                if (resolved_view == Ft.WindowView.DEFAULT) {
                    resolved_view = this.get_default_view ();
                }

                this.view_stack.visible_child_name = resolved_view.to_string ();
                this.notify_property ("view");
            }
        }

        [GtkChild]
        private unowned Ft.SizeStack size_stack;
        [GtkChild]
        private unowned Adw.ViewStack view_stack;
        [GtkChild]
        private unowned Adw.ToastOverlay toast_overlay;
        [GtkChild]
        private unowned Ft.TimerView timer_view;

        private Ft.WindowSize           _size = Ft.WindowSize.NORMAL;
        private Ft.WindowView           _view = Ft.WindowView.DEFAULT;
        private Ft.SessionManager?      session_manager = null;
        private Ft.Timer?               timer = null;
        private Ft.TimerActionGroup?    timer_action_group = null;
        private Ft.BackgroundManager?   background_manager = null;
        private Peas.ExtensionSet?      extensions = null;
        private Gtk.PopoverMenu?        primary_menu_popover = null;
        private GLib.SimpleAction?      compact_size_action = null;
        private GLib.SimpleAction?      toggle_sounds_action = null;
        private GLib.SimpleAction?      screen_overlay_action = null;
        private Adw.Toast?              last_toast = null;
        private GLib.Settings?          settings = null;
        private ulong                   timer_state_changed_id = 0;
        private ulong                   current_state_notify_id = 0;
        private ulong                   settings_changed_id = 0;
        private static uint             background_hold_id = 0U;

        construct
        {
            this.settings = Ft.get_settings ();
            this.settings_changed_id = this.settings.changed.connect (this.on_settings_changed);

            this.session_manager = Ft.SessionManager.get_default ();
            this.timer           = session_manager.timer;
            this.timer_state_changed_id = this.timer.state_changed.connect (
                    this.on_timer_state_changed);
            this.current_state_notify_id = this.session_manager.notify["current-state"].connect (
                    this.on_session_manager_notify_current_state);
            this.settings_changed_id = this.settings.changed.connect (this.on_settings_changed);

            this.timer_action_group = new Ft.TimerActionGroup ();
            this.insert_action_group ("session-manager", new Ft.SessionManagerActionGroup ());
            this.insert_action_group ("timer", this.timer_action_group);

            if (this.settings.get_boolean ("prefer-compact-size")) {
                this.size = Ft.WindowSize.COMPACT;
            }

            this.background_manager = new Ft.BackgroundManager ();

            this.notify["is-active"].connect (this.on_notify_is_active);
            this.notify["maximized"].connect (this.on_notify_maximized);

            this.update_title ();
            this.update_timer_indicator ();
            this.update_toggle_sounds_action ();
            this.update_screen_overlay_action ();

            this.extensions = new Peas.ExtensionSet.with_properties (
                    Peas.Engine.get_default (),
                    typeof (Ft.WindowExtension), {}, {});
            this.extensions.extension_added.connect (this.on_extension_added);

            foreach_extension (this.extensions,
                (object) => {
                    this.setup_extension (object);
                });
        }

        private void update_title ()
        {
            var page = this._size == Ft.WindowSize.NORMAL
                ? this.view_stack.get_page (this.view_stack.visible_child)
                : null;

            this.title = page != null ? page.title : _("Pomodoro");
        }

        private void update_timer_indicator ()
        {
            var timer_page = this.view_stack.get_page (this.timer_view);
            var timer      = Ft.Timer.get_default ();

            timer_page.needs_attention = this.view_stack.visible_child != timer_page.child &&
                                         timer.is_started ();
        }

        private void update_size_actions ()
        {
            var toggle_compact_size_action =
                    this.lookup_action ("toggle-compact-size") as GLib.SimpleAction;
            var normal_size_action =
                    this.lookup_action ("normal-size") as GLib.SimpleAction;
            var is_compact = this._size == Ft.WindowSize.COMPACT;

            if (toggle_compact_size_action == null ||
                normal_size_action == null ||
                this.compact_size_action == null) {
                return;
            }

            toggle_compact_size_action.set_enabled (!this.maximized);
            normal_size_action.set_enabled (is_compact);

            if (is_compact) {
                if (this.lookup_action ("compact-size") != null) {
                    this.remove_action ("compact-size");
                }
            }
            else {
                if (this.lookup_action ("compact-size") == null) {
                    this.add_action (this.compact_size_action);
                }

                this.compact_size_action.set_enabled (!this.maximized);
            }
        }

        private void update_toggle_sounds_action ()
        {
            this.toggle_sounds_action.set_state (
                    new GLib.Variant.boolean (this.settings.get_boolean ("sounds")));
        }

        private void update_screen_overlay_action ()
        {
            if (this.screen_overlay_action != null && this.session_manager != null)
            {
                this.screen_overlay_action.set_enabled (
                        this.settings.get_boolean ("screen-overlay") &&
                        this.session_manager.current_state.is_break () &&
                        !this.timer.is_finished ());
            }
        }

        public Ft.WindowView get_default_view ()
                                               ensures (result != Ft.WindowView.DEFAULT)
        {
            return Ft.WindowView.TIMER;
        }

        private async void close_to_background_internal (int timeout = 5000)
        {
            var window_id = yield Ft.get_window_identifier (this);

            // Check if the permission is granted
            var success = yield this.background_manager.request_background (window_id, timeout);

            if (success && this.background_manager.background_allowed)
            {
                if (Ft.Window.background_hold_id == 0U) {
                    Ft.Window.background_hold_id = this.background_manager.hold ();
                }

                this.close ();
            }
            else {
                this.show_run_in_background_dialog ();
            }
        }

        public void close_to_background ()
        {
            this.close_to_background_internal.begin ();
        }

        /**
         *  Keep the toast until window is focused.
         */
        private void dismiss_toast_once_focused (Adw.Toast toast)
        {
            toast.timeout = 0;

            var state_flags_changed_id = this.state_flags_changed.connect (
                (previous_state_flags) => {
                    var is_backdrop = Gtk.StateFlags.BACKDROP in this.get_state_flags ();

                    if (!is_backdrop) {
                        toast.timeout = TOAST_DISMISS_TIMEOUT;
                        this.toast_overlay.add_toast (toast);  // necessary for updating the timeout
                    }
                }
            );

            toast.dismissed.connect (() => {
                if (state_flags_changed_id != 0) {
                    this.disconnect (state_flags_changed_id);
                    state_flags_changed_id = 0;
                }
            });
        }

        /**
         * Monitor user activity and dismiss notification once user becomes active.
         */
        private void dismiss_toast_once_user_becomes_active (Adw.Toast toast)
        {
            // toast.timeout = 0;

            // TODO
        }

        public void add_toast (owned Adw.Toast toast)
        {
            if (toast.timeout != 0 && this._size == Ft.WindowSize.NORMAL)
            {
                if (Gtk.StateFlags.BACKDROP in this.get_state_flags ()) {
                    this.dismiss_toast_once_focused (toast);
                }
                else {
                    this.dismiss_toast_once_user_becomes_active (toast);
                }
            }

            this.toast_overlay.add_toast (toast);
        }

        private void show_close_confirmation_dialog ()
        {
            unowned var self = this;

            var dialog = new Adw.AlertDialog (
                _("Keep Timer Running?"),
                _("You can keep it running in the background. Notifications and keyboard shortcuts will still work.")
            );
            dialog.prefer_wide_layout = true;

            dialog.add_response ("quit", _("Quit"));
            dialog.set_response_appearance ("quit", Adw.ResponseAppearance.DEFAULT);

            if (this.background_manager.background_allowed) {
                // translators: Keep the app running in background.
                dialog.add_response ("run-in-background", _("Run in Background"));
                dialog.set_response_appearance ("run-in-background", Adw.ResponseAppearance.SUGGESTED);
                dialog.set_default_response ("run-in-background");
            }
            else {
                dialog.add_response ("minimize", _("Minimize Window"));
                dialog.set_response_appearance ("minimize", Adw.ResponseAppearance.SUGGESTED);
                dialog.set_default_response ("minimize");
            }

            dialog.set_close_response ("cancel");
            dialog.response.connect (
                (response) => {
                    switch (response)
                    {
                        case "run-in-background":
                            self.close_to_background ();
                            break;

                        case "minimize":
                            self.minimize ();
                            break;

                        case "quit":
                            self.application.quit ();
                            break;

                        case "cancel":
                            dialog.close ();
                            break;

                        default:
                            assert_not_reached ();
                    }
                });

            dialog.present (self);
        }

        private void show_run_in_background_dialog ()
        {
            unowned var self = this;

            var dialog = new Adw.AlertDialog (
                _("Can’t Run in Background"),
                _("Focus Timer isn’t allowed to run in the background. To change this, check the app’s permissions in the system settings.")
            );
            dialog.prefer_wide_layout = true;

            dialog.add_response ("cancel", _("Cancel"));
            dialog.set_response_appearance ("cancel", Adw.ResponseAppearance.DEFAULT);

            dialog.add_response ("quit", _("Quit"));
            dialog.set_response_appearance ("quit", Adw.ResponseAppearance.SUGGESTED);

            dialog.set_default_response ("quit");
            dialog.set_close_response ("cancel");
            dialog.response.connect (
                (response) => {
                    switch (response)
                    {
                        case "quit":
                            self.application.quit ();
                            break;

                        case "cancel":
                            dialog.close ();
                            break;

                        default:
                            assert_not_reached ();
                    }
                });

            dialog.present (self);
        }

        private void popup_primary_menu (Gtk.Widget relative_to,
                                         double     x,
                                         double     y)
        {
            var widget_point = Graphene.Point ();
            widget_point.init ((float) x, (float) y);

            var window_point = Graphene.Point ();
            if (!relative_to.compute_point (this, widget_point, out window_point)) {
                window_point.init ((float) x, (float) y);
            }

            this.primary_menu_popover.set_pointing_to (Gdk.Rectangle () {
                x = (int) window_point.x,
                y = (int) window_point.y,
                width = 1,
                height = 1
            });
            this.primary_menu_popover.popup ();
        }

        private void activate_compact_size (GLib.SimpleAction action,
                                            GLib.Variant?     parameter)
        {
            this.size = Ft.WindowSize.COMPACT;
        }

        private void activate_normal_size (GLib.SimpleAction action,
                                           GLib.Variant?     parameter)
        {
            this.size = Ft.WindowSize.NORMAL;
            this.view = Ft.WindowView.TIMER;
        }

        private void activate_toggle_compact_size (GLib.SimpleAction action,
                                                   GLib.Variant?     parameter)
        {
            this.activate_action (this._size == Ft.WindowSize.NORMAL
                    ? "compact-size"
                    : "normal-size",
                    null);
        }

        private void activate_screen_overlay (GLib.SimpleAction action,
                                              GLib.Variant?     parameter)
        {
            this.application.activate_action ("screen-overlay", null);
        }

        private void on_toggle_sounds_action_change_state (GLib.SimpleAction action,
                                                           GLib.Variant?     value)
        {
            if (value == null) {
                return;
            }

            var enabled = value.get_boolean ();

            this.settings.set_boolean ("sounds", enabled);
            action.set_state (value);

            if (this.last_toast != null) {
                this.last_toast.dismiss ();
            }

            var toast = new Adw.Toast (enabled ? _("Sounds turned on") : _("Sounds turned off"));
            this.last_toast = toast;

            this.add_toast (toast);
        }

        [GtkCallback]
        private void on_size_stack_visible_child_notify (GLib.Object    object,
                                                         GLib.ParamSpec pspec)
        {
            this.size = Ft.WindowSize.from_string (this.size_stack.visible_child_name);
        }

        [GtkCallback]
        private void on_view_stack_visible_child_notify (GLib.Object    object,
                                                         GLib.ParamSpec pspec)
        {
            var view = Ft.WindowView.from_string (this.view_stack.visible_child_name);

            this._view = this._view == Ft.WindowView.DEFAULT && this.get_default_view () == view
                    ? Ft.WindowView.DEFAULT
                    : view;

            this.update_title ();
            this.update_timer_indicator ();
        }

        [GtkCallback]
        private void on_gesture_click_pressed (Gtk.GestureClick gesture,
                                               int              n_press,
                                               double           x,
                                               double           y)
        {
            var toggle_compact_size_action = this.lookup_action ("toggle-compact-size");

            switch (gesture.get_current_button ())
            {
                case Gdk.BUTTON_PRIMARY:
                    if (n_press == 2 && toggle_compact_size_action.enabled) {
                        toggle_compact_size_action.activate (null);
                        gesture.set_state (Gtk.EventSequenceState.CLAIMED);
                    }
                    break;

                case Gdk.BUTTON_SECONDARY:
                    if (n_press == 1 && this.size == Ft.WindowSize.COMPACT) {
                        this.popup_primary_menu (gesture.widget, x, y);
                        gesture.set_state (Gtk.EventSequenceState.CLAIMED);
                    }
                    break;

                case Gdk.BUTTON_MIDDLE:
                    if (n_press == 1) {
                        this.timer_action_group?.activate_action ("start-pause-resume", null);
                        gesture.set_state (Gtk.EventSequenceState.CLAIMED);
                    }
                    break;

                default:
                    break;
            }
        }

        [GtkCallback]
        private bool on_close_request ()
        {
            if (this.background_manager.active &&
                this.background_manager.background_allowed)
            {
                return false;
            }

            if (this.timer.is_running ()) {
                this.show_close_confirmation_dialog ();

                return true;
            }

            if (this.background_manager.active &&
                !this.background_manager.background_allowed)
            {
                this.show_run_in_background_dialog ();

                return true;
            }

            this.application.quit ();

            return false;
        }

        private void on_notify_is_active (GLib.Object    object,
                                          GLib.ParamSpec pspec)
        {
            if (this.is_active && Ft.Window.background_hold_id != 0U) {
                this.background_manager.release (Ft.Window.background_hold_id);
                Ft.Window.background_hold_id = 0U;
            }
        }

        private void on_notify_maximized (GLib.Object    object,
                                          GLib.ParamSpec pspec)
        {
            this.update_size_actions ();
        }

        private void on_timer_state_changed ()
        {
            this.update_timer_indicator ();
            this.update_screen_overlay_action ();
        }

        private void on_session_manager_notify_current_state ()
        {
            this.update_screen_overlay_action ();
        }

        private void on_settings_changed (GLib.Settings settings,
                                          string        key)
        {
            switch (key)
            {
                case "sounds":
                    this.update_toggle_sounds_action ();
                    break;

                case "screen-overlay":
                    this.update_screen_overlay_action ();
                    break;
            }
        }

        private void on_extension_added (Peas.ExtensionSet extension_set,
                                         Peas.PluginInfo   plugin_info,
                                         GLib.Object       object)
        {
            this.setup_extension (object);
        }

        private void setup_extension (GLib.Object object)
        {
            var extension = (Ft.WindowExtension) object;
            extension.window = this;
        }

        private void setup_actions ()
        {
            this.compact_size_action = new GLib.SimpleAction ("compact-size", null);
            this.compact_size_action.set_enabled (false);
            this.compact_size_action.activate.connect (this.activate_compact_size);
            this.add_action (this.compact_size_action);

            var normal_size_action = new GLib.SimpleAction ("normal-size", null);
            normal_size_action.set_enabled (false);
            normal_size_action.activate.connect (this.activate_normal_size);
            this.add_action (normal_size_action);

            var toggle_compact_size_action = new GLib.SimpleAction ("toggle-compact-size", null);
            toggle_compact_size_action.set_enabled (false);
            toggle_compact_size_action.activate.connect (this.activate_toggle_compact_size);
            this.add_action (toggle_compact_size_action);

            this.toggle_sounds_action = new GLib.SimpleAction.stateful (
                    "toggle-sounds",
                    null,
                    new GLib.Variant.boolean (Ft.get_settings ().get_boolean ("sounds")));
            this.toggle_sounds_action.change_state.connect (
                    this.on_toggle_sounds_action_change_state);
            this.add_action (this.toggle_sounds_action);

            this.screen_overlay_action = new GLib.SimpleAction ("screen-overlay", null);
            this.screen_overlay_action.set_enabled (false);
            this.screen_overlay_action.activate.connect (this.activate_screen_overlay);
            this.add_action (this.screen_overlay_action);

            this.update_size_actions ();
        }

        public void parser_finished (Gtk.Builder builder)
        {
            this.setup_actions ();

            var primary_menu = builder.get_object ("primary_menu") as GLib.Menu;

            this.primary_menu_popover = new Gtk.PopoverMenu.from_model (primary_menu);
            this.primary_menu_popover.has_arrow = false;
            this.primary_menu_popover.halign = Gtk.Align.START;
            this.primary_menu_popover.set_parent (this);
        }

        public override void dispose ()
        {
            if (this.timer_state_changed_id != 0) {
                this.timer.disconnect (this.timer_state_changed_id);
                this.timer_state_changed_id = 0;
            }

            if (this.current_state_notify_id != 0) {
                this.session_manager.disconnect (this.current_state_notify_id);
                this.current_state_notify_id = 0;
            }

            if (this.settings_changed_id != 0) {
                this.settings.disconnect (this.settings_changed_id);
                this.settings_changed_id = 0;
            }

            if (this.primary_menu_popover != null) {
                this.primary_menu_popover.unparent ();
                this.primary_menu_popover = null;
            }

            this.extensions = null;
            this.background_manager = null;
            this.timer_action_group = null;
            this.compact_size_action = null;
            this.toggle_sounds_action = null;
            this.screen_overlay_action = null;
            this.last_toast = null;
            this.settings = null;

            base.dispose ();
        }
    }
}
