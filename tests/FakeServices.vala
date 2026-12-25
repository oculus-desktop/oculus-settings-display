/* Stand-ins for mutter, the colour daemon, the sensor proxy and the audio sharing service. They answer from a
 * thread of their own because the plug calls them synchronously. */

[DBus (name = "org.gnome.Mutter.DisplayConfig")]
public class FakeMutter : Object {
    public bool night_light_supported { get { return true; } }
    public signal void monitors_changed ();

    /* What the panel last asked to be applied, as "x,y scale transform primary connector:mode" per screen */
    public static string applied = "";
    public static int apply_count = 0;
    public static bool global_scale = false;
    public static bool external_disabled = false;
    public static bool refuse = false;

    private static GLib.HashTable<string, Variant> table () {
        return new GLib.HashTable<string, Variant> (str_hash, str_equal);
    }

    private static MutterReadMonitorMode mode (string id, int width, int height, double rate, bool current,
                                               bool preferred, bool variable = false) {
        var properties = table ();
        if (current) {
            properties["is-current"] = true;
        }

        if (preferred) {
            properties["is-preferred"] = true;
        }

        if (variable) {
            properties["refresh-rate-mode"] = "variable";
        }

        return MutterReadMonitorMode () {
            id = id, width = width, height = height, frequency = rate, preferred_scale = 1.0,
            supported_scales = { 1.0, 2.0 }, properties = properties
        };
    }

    private static MutterReadMonitorInfo laptop_info () {
        return MutterReadMonitorInfo () { connector = "eDP-1", vendor = "AAA", product = "Panel", serial = "1" };
    }

    private static MutterReadMonitorInfo external_info () {
        return MutterReadMonitorInfo () { connector = "HDMI-1", vendor = "BBB", product = "Screen", serial = "2" };
    }

    public void get_current_state (out uint serial, out MutterReadMonitor[] monitors,
                                   out MutterReadLogicalMonitor[] logical_monitors,
                                   out GLib.HashTable<string, Variant> properties) throws DBusError, IOError {
        serial = 7;
        var laptop_properties = table ();
        laptop_properties["display-name"] = "Built-in Display";
        laptop_properties["is-builtin"] = true;
        var external_properties = table ();
        external_properties["display-name"] = "Big Screen";

        monitors = {
            MutterReadMonitor () {
                monitor = laptop_info (),
                modes = {
                    mode ("1920x1080@60", 1920, 1080, 60.0, false, true),
                    // The variable twin is the current one, as the VRR policy leaves it
                    mode ("1920x1080@60+vrr", 1920, 1080, 60.0, true, false, true),
                    mode ("1920x1080@48", 1920, 1080, 48.0, false, false),
                    mode ("1280x800@60", 1280, 800, 60.0, false, false),
                    mode ("640x480@60", 640, 480, 60.0, false, false)
                },
                properties = laptop_properties
            },
            MutterReadMonitor () {
                monitor = external_info (),
                modes = {
                    mode ("2560x1440@60", 2560, 1440, 60.0, true, true),
                    mode ("1920x1080@60", 1920, 1080, 60.0, false, false)
                },
                properties = external_properties
            }
        };

        MutterReadLogicalMonitor[] logical = {
            MutterReadLogicalMonitor () {
                x = 0, y = 0, scale = 1.0, transform = DisplayTransform.NORMAL, primary = true,
                monitors = { laptop_info () }, properties = table ()
            }
        };
        if (!external_disabled) {
            logical += MutterReadLogicalMonitor () {
                x = 1920, y = 0, scale = 1.0, transform = DisplayTransform.NORMAL, primary = false,
                monitors = { external_info () }, properties = table ()
            };
        }

        logical_monitors = logical;

        properties = table ();
        properties["global-scale-required"] = global_scale;
        properties["supports-mirroring"] = true;
        properties["layout-mode"] = (uint32) 1;
        properties["max-screen-size"] = new Variant ("(ii)", 16384, 16384);
    }

    public void apply_monitors_config (uint serial, MutterApplyMethod method,
                                       MutterWriteLogicalMonitor[] logical_monitors,
                                       GLib.HashTable<string, Variant> properties) throws DBusError, IOError {
        if (refuse) {
            throw new IOError.FAILED ("that layout cannot be shown");
        }

        var text = new StringBuilder ();
        foreach (var logical in logical_monitors) {
            text.append_printf ("%d,%d %g %d %s", logical.x, logical.y, logical.scale, (int) logical.transform,
                                logical.primary ? "primary" : "-");
            foreach (var monitor in logical.monitors) {
                text.append_printf (" %s:%s", monitor.connector, monitor.monitor_mode);
            }

            text.append_c (';');
        }

        applied = "%u %d %s".printf (serial, (int) method, text.str);
        AtomicInt.inc (ref apply_count);
    }
}

[DBus (name = "org.gnome.SettingsDaemon.Color")]
public class FakeColor : Object {
    public static int snoozed = 0;

    public bool disabled_until_tomorrow {
        get { return AtomicInt.get (ref snoozed) != 0; }
        set { AtomicInt.set (ref snoozed, value ? 1 : 0); }
    }
}

[DBus (name = "net.hadess.SensorProxy")]
public class FakeSensor : Object {
    public bool has_accelerometer { get { return true; } }
}

[DBus (name = "com.oculusdesktop.AudioNetwork1")]
public class FakeAudio : Object {
    public static string cast = "";

    public string cast_devices { owned get { return """[{"id":"tv","name":"Living Room TV"}]"""; } }

    public void start_cast (string id, string source) throws DBusError, IOError {
        cast = "%s %s".printf (id, source);
    }
}

/* The toolkit asks the desktop portal for the colour scheme and clock format */
[DBus (name = "org.freedesktop.portal.Settings")]
public class FakePortal : Object {
    public Variant read_one (string space, string key) throws DBusError, IOError {
        switch (key) {
            case "color-scheme":
                return new Variant.uint32 (0);
            case "clock-format":
                return new Variant.string ("24h");
            default:
                throw new IOError.NOT_FOUND ("no such setting");
        }
    }

    public Variant read (string space, string key) throws DBusError, IOError {
        return new Variant.variant (read_one (space, key));
    }
}

void start_fake_services () {
    var ready = new AsyncQueue<string> ();
    new Thread<void> ("services", () => {
        var context = new MainContext ();
        context.push_thread_default ();
        try {
            var connection = new DBusConnection.for_address_sync (
                Environment.get_variable ("DBUS_SESSION_BUS_ADDRESS"),
                DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION);
            connection.register_object ("/org/gnome/Mutter/DisplayConfig", new FakeMutter ());
            connection.register_object ("/org/gnome/SettingsDaemon/Color", new FakeColor ());
            connection.register_object ("/net/hadess/SensorProxy", new FakeSensor ());
            connection.register_object ("/com/oculusdesktop/AudioNetwork1", new FakeAudio ());
            connection.register_object ("/org/freedesktop/portal/desktop", new FakePortal ());
            string[] names = {
                "org.freedesktop.portal.Desktop",
                "org.gnome.Mutter.DisplayConfig", "org.gnome.SettingsDaemon.Color",
                "net.hadess.SensorProxy", "com.oculusdesktop.AudioNetwork1"
            };
            foreach (unowned string name in names) {
                connection.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                                      "RequestName", new Variant ("(su)", name, 0), null,
                                      DBusCallFlags.NONE, -1);
            }

            ready.push ("ready");
            new MainLoop (context).run ();
        } catch (Error e) {
            error (e.message);
        }
    });
    ready.pop ();
}
