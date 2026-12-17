/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* Plays a screen or window, with its sound, on a Chromecast or a TV with one built in. It is the same thing the Cast
 * tile in Quick Settings does; here for anyone looking for it among the displays. Hidden until there is a device. */
public class Display.CastScreenButton : Gtk.Box {
    private DBusProxy? service = null;
    private Gtk.MenuButton menu;
    private Gtk.Popover popover;
    private Gtk.Box list;

    construct {
        visible = false;
        list = new Gtk.Box (VERTICAL, 6) {
            margin_top = 9,
            margin_bottom = 9,
            margin_start = 9,
            margin_end = 9
        };
        popover = new Gtk.Popover () {
            child = list
        };
        menu = new Gtk.MenuButton () {
            label = _("Cast Screen…"),
            popover = popover
        };
        append (menu);

        DBusProxy.create_for_bus.begin (
            BusType.SESSION, DBusProxyFlags.DO_NOT_AUTO_START, null,
            "com.oculusdesktop.AudioNetwork1", "/com/oculusdesktop/AudioNetwork1", "com.oculusdesktop.AudioNetwork1", null,
            (obj, res) => {
                try {
                    service = DBusProxy.create_for_bus.end (res);
                    service.g_properties_changed.connect (() => update ());
                    service.notify["g-name-owner"].connect (() => update ());
                    update ();
                } catch (Error e) {
                    debug ("The audio sharing service is not available: %s", e.message);
                }
            }
        );
    }

    private void update () {
        for (var child = list.get_first_child (); child != null; child = list.get_first_child ()) {
            list.remove (child);
        }

        visible = false;
        var value = service != null && service.get_name_owner () != null ? service.get_cached_property ("CastDevices") : null;
        if (value == null) {
            return;
        }

        try {
            foreach (var element in Json.from_string (value.get_string ()).get_array ().get_elements ()) {
                var device = element.get_object ();
                var id = device.get_string_member_with_default ("id", "");
                var button = new Gtk.Button.with_label (device.get_string_member_with_default ("name", id)) {
                    has_frame = false
                };
                button.clicked.connect (() => {
                    popover.popdown ();
                    service.call.begin ("StartCast", new Variant ("(ss)", id, "screen"), DBusCallFlags.NONE, -1, null,
                                        (obj, res) => {
                        try {
                            service.call.end (res);
                        } catch (Error e) {
                            warning ("Could not cast the screen: %s", e.message);
                        }
                    });
                });
                list.append (button);
                visible = true;
            }
        } catch (Error e) {
            debug ("Cast devices: %s", e.message);
        }
    }
}
