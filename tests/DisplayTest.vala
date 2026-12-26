/* usage: display-test model|view|pages */

[CCode (cname = "g_assert_cmpint", cheader_filename = "glib.h")]
extern void assert_cmpint64 (int64 n1, CompareOperator cmp, int64 n2);

delegate bool Condition ();

void wait_until (Condition condition) {
    var deadline = get_monotonic_time () + 5 * TimeSpan.SECOND;
    while (!condition ()) {
        assert_cmpint64 (get_monotonic_time (), CompareOperator.LT, deadline);
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (2000);
        }
    }
}

void spin (uint milliseconds) {
    var deadline = get_monotonic_time () + milliseconds * TimeSpan.MILLISECOND;
    while (get_monotonic_time () < deadline) {
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (2000);
        }
    }
}

/* Every widget of a type below the root, in tree order */
Gee.ArrayList<Gtk.Widget> find_all (Gtk.Widget root, Type type) {
    var found = new Gee.ArrayList<Gtk.Widget> ();
    if (root.get_type ().is_a (type)) {
        found.add (root);
    }

    for (var child = root.get_first_child (); child != null; child = child.get_next_sibling ()) {
        found.add_all (find_all (child, type));
    }

    return found;
}

Gtk.Button button_labelled (Gtk.Widget root, string label) {
    foreach (var widget in find_all (root, typeof (Gtk.Button))) {
        if (((Gtk.Button) widget).label == label) {
            return (Gtk.Button) widget;
        }
    }

    error ("no button %s", label);
}

unowned Display.MonitorManager manager () {
    return Display.MonitorManager.get_default ();
}

Display.VirtualMonitor screen (string connector) {
    foreach (var virtual_monitor in manager ().virtual_monitors) {
        if (virtual_monitor.monitors[0].connector == connector) {
            return virtual_monitor;
        }
    }

    error ("no screen %s", connector);
}

void test_state_is_read () {
    assert_cmpint (manager ().monitor_number, CompareOperator.EQ, 2);
    assert_cmpint (manager ().virtual_monitor_number, CompareOperator.EQ, 2);
    assert_false (manager ().is_mirrored);
    assert_true (manager ().night_light_supported);
    assert_true (manager ().mirroring_supported);
    assert_true (manager ().fractional_scale_enabled);
    assert_false (manager ().global_scale_required);
    assert_cmpint (manager ().max_width, CompareOperator.EQ, 16384);

    var laptop = screen ("eDP-1");
    assert_cmpstr (laptop.get_display_name (), CompareOperator.EQ, "Built-in Display");
    assert_true (laptop.monitor.is_builtin);
    assert_true (laptop.monitor.has_variable_mode);
    assert_true (laptop.primary);
    // The panel edits the fixed twin, never pinning the variable mode
    assert_cmpstr (laptop.monitor.current_mode.id, CompareOperator.EQ, "1920x1080@60");

    // Reading again keeps the same objects
    manager ().get_monitor_config ();
    assert_cmpint (manager ().monitor_number, CompareOperator.EQ, 2);
    assert_cmpint (manager ().virtual_monitor_number, CompareOperator.EQ, 2);
}

void test_modes_and_scales () {
    assert_cmpstr (Display.MonitorMode.get_resolution_string (1920, 1080, true), CompareOperator.EQ,
                   "1920\u2005×\u20051080 (16∶9)");
    assert_cmpstr (Display.MonitorMode.get_resolution_string (1280, 800, true), CompareOperator.EQ,
                   "1280\u2005×\u2005800 (16∶10)");
    assert_cmpstr (Display.MonitorMode.get_resolution_string (1024, 768, true), CompareOperator.EQ,
                   "1024\u2005×\u2005768 (4∶3)");
    assert_cmpstr (Display.MonitorMode.get_resolution_string (1280, 1024, true), CompareOperator.EQ,
                   "1280\u2005×\u20051024 (5∶4)");
    assert_cmpstr (Display.MonitorMode.get_resolution_string (1080, 1080, true), CompareOperator.EQ,
                   "1080\u2005×\u20051080 (1∶1)");
    assert_cmpstr (Display.MonitorMode.get_resolution_string (1920, 1080, false), CompareOperator.EQ,
                   "1920\u2005×\u20051080");

    var laptop = screen ("eDP-1");
    int width, height;
    laptop.scale = 2.0;
    laptop.get_current_mode_size (out width, out height);
    assert_cmpint (width, CompareOperator.EQ, 960);
    assert_cmpint (height, CompareOperator.EQ, 540);
    laptop.scale = 1.0;

    // A screen that is off is sized by the mode it would come back with
    laptop.is_active = false;
    laptop.get_current_mode_size (out width, out height);
    assert_cmpint (width, CompareOperator.EQ, 1920);
    laptop.is_active = true;

    var mode = laptop.get_mode_for_resolution (1280, 800);
    assert_nonnull (mode);
    assert_null (laptop.get_mode_for_resolution (1, 1));
    laptop.set_current_mode (mode);
    assert_cmpstr (laptop.monitor.current_mode.id, CompareOperator.EQ, "1280x800@60");
    assert_cmpstr (laptop.monitor.preferred_mode.id, CompareOperator.EQ, "1920x1080@60");
    laptop.set_current_mode (laptop.monitor.preferred_mode);

    assert_cmpfloat (laptop.monitor.get_max_scale (), CompareOperator.EQ, 2.0);
    assert_cmpstr (DisplayTransform.ROTATION_90.to_string (), CompareOperator.EQ, "Clockwise");
    assert_cmpstr (DisplayTransform.FLIPPED_ROTATION_270.to_string (), CompareOperator.EQ,
                   "Flipped Counterclockwise");
    assert_cmpstr (new Display.VirtualMonitor.Scale (1.25).string_representation, CompareOperator.EQ, "125 %");
}

void test_apply_and_mirror () {
    var external = screen ("HDMI-1");
    // Mutter wants the layout to start at 0,0 whatever was dragged where
    screen ("eDP-1").x = -100;
    external.x = 1820;
    try {
        manager ().set_monitor_config ();
    } catch (Error e) {
        error (e.message);
    }

    assert_true (FakeMutter.applied.has_prefix ("7 2 "));
    assert_true ("0,0 1 0 primary eDP-1:1920x1080@60;" in FakeMutter.applied);
    assert_true ("1920,0 1 0 - HDMI-1:2560x1440@60;" in FakeMutter.applied);

    manager ().enable_clone_mode ();
    assert_true (manager ().is_mirrored);
    var clone = manager ().virtual_monitors[0];
    assert_true (clone.is_mirror);
    assert_cmpstr (clone.get_display_name (), CompareOperator.EQ, "Mirrored Display");
    // Only the size both screens can show is on offer, and it is picked on both
    foreach (var mode in clone.get_available_modes ()) {
        assert_cmpint (mode.width, CompareOperator.EQ, 1920);
    }

    foreach (var monitor in clone.monitors) {
        assert_cmpint (monitor.current_mode.width, CompareOperator.EQ, 1920);
    }

    manager ().disable_clone_mode ();
    assert_cmpint (manager ().virtual_monitor_number, CompareOperator.EQ, 2);
    assert_cmpstr (screen ("HDMI-1").monitor.current_mode.id, CompareOperator.EQ, "2560x1440@60");

    try {
        var before = FakeMutter.apply_count;
        manager ().set_scale_on_all_monitors (0);
        manager ().set_scale_on_all_monitors (5);
        assert_cmpint (FakeMutter.apply_count, CompareOperator.EQ, before);
        manager ().set_scale_on_all_monitors (2);
        assert_cmpint (FakeMutter.apply_count, CompareOperator.EQ, before + 1);
        assert_true (" 2 0 " in FakeMutter.applied);
    } catch (Error e) {
        error (e.message);
    }
}

void test_layout_is_remembered () {
    var layouts = new Display.MonitorLayoutManager ();
    var external = screen ("HDMI-1");
    external.x = 0;
    external.y = 1080;
    external.transform = DisplayTransform.ROTATION_180;
    layouts.save_layout (manager ().virtual_monitors);

    external.x = 5;
    external.y = 5;
    external.transform = DisplayTransform.NORMAL;
    layouts.arrange_monitors (manager ().virtual_monitors);
    assert_cmpint (external.x, CompareOperator.EQ, 0);
    assert_cmpint (external.y, CompareOperator.EQ, 1080);
    assert_true (external.transform == DisplayTransform.ROTATION_180);
}

void test_disabled_screen () {
    FakeMutter.external_disabled = true;
    new Settings ("io.elementary.settings.display").reset ("preferred-display-layouts");
    manager ().get_monitor_config ();
    assert_cmpint (manager ().virtual_monitor_number, CompareOperator.EQ, 2);
    assert_false (screen ("HDMI-1").is_active);
    try {
        manager ().set_monitor_config ();
    } catch (Error e) {
        error (e.message);
    }

    assert_false ("HDMI-1" in FakeMutter.applied);
}

void show (Gtk.Widget child) {
    var window = new Gtk.Window () { child = child, default_width = 900, default_height = 600 };
    window.present ();
    spin (300);
}

/* The controls of one screen's card */
Gtk.Widget card (Gtk.Widget view, string connector) {
    foreach (var widget in find_all (view, typeof (Display.DisplayWidget))) {
        if (((Display.DisplayWidget) widget).virtual_monitor.monitors[0].connector == connector) {
            return widget;
        }
    }

    error ("no card for %s", connector);
}

void test_view () {
    var view = new Display.DisplaysView ();
    show (view);
    var apply = button_labelled (view, "Apply");
    assert_cmpuint (find_all (view, typeof (Display.DisplayWidget)).size, CompareOperator.EQ, 2);

    var external = card (view, "HDMI-1");
    var external_screen = screen ("HDMI-1");

    // The star makes a screen the primary one, which then cannot be switched off
    ((Gtk.Button) find_all (external, typeof (Gtk.Button))[0]).clicked ();
    assert_true (external_screen.primary);
    assert_false (screen ("eDP-1").primary);
    assert_false (((Gtk.Widget) find_all (external, typeof (Granite.SwitchModelButton))[0]).sensitive);
    assert_true (apply.sensitive);

    // Turning the screen on its side
    var rotation = (Gtk.DropDown) find_all (external, typeof (Gtk.DropDown))[0];
    rotation.selected = 1;
    assert_true (external_screen.transform == DisplayTransform.ROTATION_90);

    var resolution = (Gtk.ComboBox) find_all (external, typeof (Gtk.ComboBox))[0];
    resolution.active = 1;
    assert_cmpint (external_screen.monitor.current_mode.width, CompareOperator.EQ, 1920);

    apply.clicked ();
    assert_false (apply.sensitive);
    assert_true ("HDMI-1:1920x1080@60" in FakeMutter.applied);
    assert_true (" 1 primary HDMI-1" in FakeMutter.applied);

    // A layout mutter refuses is reported
    FakeMutter.refuse = true;
    rotation = (Gtk.DropDown) find_all (card (view, "HDMI-1"), typeof (Gtk.DropDown))[0];
    rotation.selected = 0;
    apply.clicked ();
    var reported = false;
    var toplevels = Gtk.Window.get_toplevels ();
    for (uint i = 0; i < toplevels.get_n_items (); i++) {
        var dialog = toplevels.get_item (i) as Granite.MessageDialog;
        if (dialog != null && dialog.visible) {
            assert_cmpstr (dialog.primary_text, CompareOperator.EQ, "Failed to apply display settings");
            reported = true;
        }
    }

    assert_true (reported);
    FakeMutter.refuse = false;

    // The laptop's refresh rates leave the variable twin out
    var rates = (Gtk.ComboBox) find_all (card (view, "eDP-1"), typeof (Gtk.ComboBox))[1];
    assert_cmpint (rates.model.iter_n_children (null), CompareOperator.EQ, 2);
    rates.active = 1;
    assert_cmpstr (screen ("eDP-1").monitor.current_mode.id, CompareOperator.EQ, "1920x1080@48");

    // Switching a screen off
    var use = (Granite.SwitchModelButton) find_all (card (view, "eDP-1"), typeof (Granite.SwitchModelButton))[0];
    use.active = false;
    assert_false (screen ("eDP-1").is_active);
    assert_true (card (view, "eDP-1").has_css_class ("disabled"));
    spin (100);
    use.active = true;
    assert_false (card (view, "eDP-1").has_css_class ("disabled"));

    var action_bar = find_all (view, typeof (Gtk.ActionBar))[0];
    var mirror = (Gtk.Switch) find_all (action_bar, typeof (Gtk.Switch))[0];
    mirror.active = true;
    spin (100);
    assert_true (manager ().is_mirrored);
    assert_cmpuint (find_all (view, typeof (Display.DisplayWidget)).size, CompareOperator.EQ, 1);
    assert_true (apply.sensitive);
    mirror.active = false;
    spin (100);
    assert_cmpuint (find_all (view, typeof (Display.DisplayWidget)).size, CompareOperator.EQ, 2);

    // The Detect button reads the screens afresh
    button_labelled (view, "Detect Displays").clicked ();
    assert_cmpuint (find_all (view, typeof (Display.DisplayWidget)).size, CompareOperator.EQ, 2);
}

void test_cast_button () {
    var button = new Display.CastScreenButton ();
    show (button);
    wait_until (() => button.visible);
    var menu = (Gtk.MenuButton) button.get_first_child ();
    button_labelled (menu.popover, "Living Room TV").clicked ();
    wait_until (() => FakeAudio.cast != "");
    assert_cmpstr (FakeAudio.cast, CompareOperator.EQ, "tv screen");
}

bool has_schema (string id) {
    return SettingsSchemaSource.get_default ().lookup (id, true) != null;
}

void test_night_light () {
    if (!has_schema ("org.gnome.settings-daemon.plugins.color")) {
        Test.skip ("the colour daemon's settings are not installed");
        return;
    }

    var settings = new Settings ("org.gnome.settings-daemon.plugins.color");
    var view = new Display.NightLightView ();
    var enabled = (Gtk.Switch) find_all (view, typeof (Gtk.Switch))[0];
    var warmth = (Gtk.Scale) find_all (view, typeof (Gtk.Scale))[0];
    assert_false (warmth.sensitive);

    var night_light = Display.NightLightManager.get_instance ();
    night_light.snoozed = true;
    wait_until (() => AtomicInt.get (ref FakeColor.snoozed) == 1);

    // Turning Night Light on ends a snooze
    enabled.active = true;
    wait_until (() => AtomicInt.get (ref FakeColor.snoozed) == 0);
    assert_true (settings.get_boolean ("night-light-enabled"));
    assert_true (warmth.sensitive);

    warmth.adjustment.value = 2000;
    assert_cmpuint (settings.get_uint ("night-light-temperature"), CompareOperator.EQ, 2000);

    var picker = (Granite.TimePicker) find_all (view, typeof (Granite.TimePicker))[0];
    picker.time = new DateTime.local (1, 1, 1, 21, 30, 0);
    picker.time_changed ();
    assert_cmpfloat (settings.get_double ("night-light-schedule-from"), CompareOperator.EQ, 21.5);
    picker = (Granite.TimePicker) find_all (view, typeof (Granite.TimePicker))[1];
    picker.time = new DateTime.local (1, 1, 1, 6, 15, 0);
    picker.time_changed ();
    assert_cmpfloat (settings.get_double ("night-light-schedule-to"), CompareOperator.EQ, 6.25);
}

void test_filters () {
    if (!has_schema ("io.elementary.desktop.wm.accessibility")) {
        Test.skip ("the window manager's settings are not installed");
        return;
    }

    var settings = new Settings ("io.elementary.desktop.wm.accessibility");
    var view = new Display.FiltersView ();
    var radios = find_all (view, typeof (Gtk.CheckButton));
    var strength = (Gtk.Scale) find_all (view, typeof (Gtk.Scale))[0];
    string[] filters = {
        "none", "protanopia", "protanopia-high-contrast", "deuteranopia", "deuteranopia-high-contrast", "tritanopia"
    };
    for (int i = filters.length - 1; i >= 0; i--) {
        ((Gtk.CheckButton) radios[i]).active = true;
        assert_cmpstr (settings.get_string ("colorblindness-correction-filter"), CompareOperator.EQ, filters[i]);
    }

    assert_false (strength.sensitive);
    settings.set_string ("colorblindness-correction-filter", "tritanopia");
    assert_true (((Gtk.CheckButton) radios[5]).active);
    assert_true (strength.sensitive);
}

void test_search () {
    var plug = new Display.Plug ();
    Gee.TreeMap<string, string>? results = null;
    plug.search.begin ("night", (obj, res) => results = plug.search.end (res));
    wait_until (() => results != null);
    assert_cmpstr (results["Displays → Night Light"], CompareOperator.EQ, "night-light");
    assert_cmpstr (results["Displays → Rotation lock"], CompareOperator.EQ, "displays");
    assert_cmpstr (results["Displays → Filters → Grayscale"], CompareOperator.EQ, "filters");

    // Every page the search points at is one the plug can be asked to show
    var stack = ((Marble.SettingsView) find_all (plug.get_widget (), typeof (Marble.SettingsView))[0]).stack;
    plug.search_callback ("displays");
    assert_cmpstr (stack.visible_child_name, CompareOperator.EQ, "displays");
}

/* The fixture of every case: the stand-ins behave, no layout is remembered and the screens are read afresh */
void screens_up () {
    FakeMutter.applied = "";
    FakeMutter.external_disabled = false;
    FakeMutter.refuse = false;
    FakeAudio.cast = "";
    AtomicInt.set (ref FakeColor.snoozed, 0);
    new Settings ("io.elementary.settings.display").reset ("preferred-display-layouts");
    manager ().get_monitor_config ();
}

void reset_schema (string id) {
    if (has_schema (id)) {
        var settings = new Settings (id);
        string[] keys = settings.settings_schema.list_keys ();
        foreach (unowned var key in keys) {
            settings.reset (key);
        }
    }
}

/* Closes the windows the case opened and puts back what it changed */
void screens_down () {
    foreach (var top in Gtk.Window.list_toplevels ()) {
        if (top is Gtk.Window && top.visible) {
            ((Gtk.Window) top).destroy ();
        }
    }
    reset_schema ("org.gnome.settings-daemon.plugins.color");
    reset_schema ("io.elementary.desktop.wm.accessibility");
}

void add_case (TestSuite suite, string name, owned TestFixtureFunc test) {
    suite.add (new TestCase (name, screens_up, (owned) test, screens_down));
}

int main (string[] args) {
    // Everything here talks to the stand-ins, so without a bus of its own the test does not run
    if (Environment.find_program_in_path ("dbus-daemon") == null) {
        return 77;
    }

    var area = args.length > 1 ? args[1] : "model";
    var display = Environment.get_variable ("DISPLAY"); // up () unsets it
    var bus = new TestDBus (TestDBusFlags.NONE);
    bus.up ();
    if (display != null) {
        Environment.set_variable ("DISPLAY", display, true);
    }

    Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", bus.get_bus_address (), true);
    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    if (!Gtk.init_check ()) {
        bus.stop ();
        return 77;
    }

    Adw.init ();
    start_fake_services ();

    var suite = new TestSuite (area);
    switch (area) {
        case "model":
            add_case (suite, "state", test_state_is_read);
            add_case (suite, "modes-and-scales", test_modes_and_scales);
            add_case (suite, "apply-and-mirror", test_apply_and_mirror);
            add_case (suite, "layout", test_layout_is_remembered);
            add_case (suite, "disabled-screen", test_disabled_screen);
            break;
        case "view":
            add_case (suite, "displays", test_view);
            break;
        default:
            add_case (suite, "cast", test_cast_button);
            add_case (suite, "night-light", test_night_light);
            add_case (suite, "filters", test_filters);
            add_case (suite, "search", test_search);
            break;
    }
    TestSuite.get_root ().add_suite ((owned) suite);

    var result = Test.run ();
    Process.exit (result); // disposing of the TestDBus would wait half a minute
}
