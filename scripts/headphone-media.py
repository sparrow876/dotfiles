#!/usr/bin/env python3
"""Headphone media controls: tells Bluetooth headphones what's playing, so
their buttons and wear sensor work like with a phone.

Why: headphones like the Sennheiser ACCENTUM Plus only send "pause" when you
take them off (Smart Pause) if they know the laptop is playing. A phone tells
them; on Linux a program has to register a "media player" with BlueZ for that.
MPD's MPRIS bridge (mpdris2-rs 1.1.2) can't be registered as is: BlueZ rejects
its track data (mpris:length is uint64, the spec says int64; trackNumber is a
string). So this service registers ONE player of its own with BlueZ, with
correct data, mirroring all MPRIS players (MPD via mpdris2-rs, Zen, mpv, ...):

  * "playing" whenever any player plays (status sent to the headphones)
  * Pause / Stop from the headphones (take off, tap): pause every player that
    is playing and remember them; Play (put on, tap): resume those players
    (none remembered: the last one that played)
  * Next / Previous: the playing (or last) player
  * the headphones disconnect while audio streams to them (switched off,
    battery, out of range): pause, instead of carrying on through the
    laptop speakers

It adds nothing to the session's MPRIS players, so the bar and playerctl see
the same players as before. Runs as headphone-media.service (started from
hypr/conf/autostart.lua). Log: journalctl --user -u headphone-media
Test without BlueZ: headphone-media.py --session-test (exports the control
object on the session bus at /org/rice/HeadphoneMedia for busctl --user).
"""
import sys
import time

from gi.repository import Gio, GLib

OBJ_PATH = "/org/rice/HeadphoneMedia"
MPRIS_PREFIX = "org.mpris.MediaPlayer2."
MPRIS_PATH = "/org/mpris/MediaPlayer2"
PLAYER_IFACE = "org.mpris.MediaPlayer2.Player"
PROPS_IFACE = "org.freedesktop.DBus.Properties"

XML = f"""
<node>
 <interface name="{PLAYER_IFACE}">
  <method name="Next"/><method name="Previous"/><method name="Pause"/>
  <method name="PlayPause"/><method name="Stop"/><method name="Play"/>
  <method name="Seek"><arg name="Offset" type="x" direction="in"/></method>
  <method name="SetPosition"><arg name="TrackId" type="o" direction="in"/><arg name="Position" type="x" direction="in"/></method>
  <property name="PlaybackStatus" type="s" access="read"/>
  <property name="LoopStatus" type="s" access="read"/>
  <property name="Rate" type="d" access="read"/>
  <property name="Shuffle" type="b" access="read"/>
  <property name="Metadata" type="a{{sv}}" access="read"/>
  <property name="Position" type="x" access="read"/>
  <property name="MinimumRate" type="d" access="read"/>
  <property name="MaximumRate" type="d" access="read"/>
  <property name="CanGoNext" type="b" access="read"/>
  <property name="CanGoPrevious" type="b" access="read"/>
  <property name="CanPlay" type="b" access="read"/>
  <property name="CanPause" type="b" access="read"/>
  <property name="CanSeek" type="b" access="read"/>
  <property name="CanControl" type="b" access="read"/>
 </interface>
</node>"""


def log(*parts):
    print(time.strftime("%H:%M:%S"), *parts, flush=True)


class Players:
    """The session's MPRIS players and what they're doing."""

    def __init__(self, bus, on_change):
        self.bus = bus
        self.on_change = on_change
        self.players = {}       # bus name -> {"owner", "status", "meta"}
        self.last = None        # last player that was playing
        self.resume = []        # players we paused, to resume on Play
        bus.signal_subscribe("org.freedesktop.DBus", "org.freedesktop.DBus", "NameOwnerChanged",
                             "/org/freedesktop/DBus", None, Gio.DBusSignalFlags.NONE, self._owner_changed)
        bus.signal_subscribe(None, PROPS_IFACE, "PropertiesChanged", MPRIS_PATH, PLAYER_IFACE,
                             Gio.DBusSignalFlags.NONE, self._props_changed)
        names = bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                              "ListNames", None, None, Gio.DBusCallFlags.NONE, -1, None).unpack()[0]
        for name in names:
            if name.startswith(MPRIS_PREFIX):
                self._add(name)

    def _add(self, name, retries=(1, 3, 10)):
        """Read a player's state. One that is still busy starting (mpv loading a
        video) is asked again after 1, 3 and 10 more seconds."""
        if name in self.players:
            return
        try:
            owner = self.bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                                       "GetNameOwner", GLib.Variant("(s)", (name,)), None,
                                       Gio.DBusCallFlags.NONE, 2000, None).unpack()[0]
            props = self.bus.call_sync(name, MPRIS_PATH, PROPS_IFACE, "GetAll", GLib.Variant("(s)", (PLAYER_IFACE,)),
                                       None, Gio.DBusCallFlags.NONE, 2000, None).unpack()[0]
        except GLib.Error as e:
            log("can't read player", name, e.message)
            gone = e.matches(Gio.dbus_error_quark(), Gio.DBusError.NAME_HAS_NO_OWNER)
            if retries and not gone:
                GLib.timeout_add_seconds(retries[0], lambda: self._add(name, retries[1:]) and False)
            return
        self.players[name] = {"owner": owner, "status": props.get("PlaybackStatus", "Stopped"),
                              "meta": props.get("Metadata", {})}
        if self.players[name]["status"] == "Playing":
            self.last = name
        self.on_change()

    def _owner_changed(self, _c, _s, _p, _i, _m, params):
        name, old, new = params.unpack()
        if not name.startswith(MPRIS_PREFIX):
            return
        if old and name in self.players:
            del self.players[name]
            self.on_change()
        if new:
            GLib.timeout_add(300, lambda: self._add(name) and False)

    def _props_changed(self, _c, sender, _path, _i, _m, params):
        _iface, changed, _inv = params.unpack()
        for name, p in self.players.items():
            if p["owner"] == sender:
                if "PlaybackStatus" in changed:
                    p["status"] = changed["PlaybackStatus"]
                    if p["status"] == "Playing":
                        self.last = name
                        self.resume = []  # playing again by other means: forget old resume list
                if "Metadata" in changed:
                    p["meta"] = changed["Metadata"]
                self.on_change()
                return

    def playing(self):
        return [n for n, p in self.players.items() if p["status"] == "Playing"]

    def active(self):
        playing = self.playing()
        if playing:
            # MPD first when several play at once
            return next((n for n in playing if n.endswith(".mpd")), playing[0])
        if self.last in self.players:
            return self.last
        return next(iter(self.players), None)

    def status(self):
        if self.playing():
            return "Playing"
        return "Paused" if any(p["status"] == "Paused" for p in self.players.values()) else "Stopped"

    def call(self, name, method):
        self.bus.call(name, MPRIS_PATH, PLAYER_IFACE, method, None, None, Gio.DBusCallFlags.NONE, 2000, None, None)

    def pause_all(self, why):
        playing = self.playing()
        if not playing:
            return
        log(why, "-> pause", ", ".join(n[len(MPRIS_PREFIX):] for n in playing))
        self.resume = playing
        for n in playing:
            self.call(n, "Pause")

    def play(self, why):
        targets = [n for n in self.resume if n in self.players] or ([self.active()] if self.active() else [])
        self.resume = []
        if targets:
            log(why, "-> play", ", ".join(n[len(MPRIS_PREFIX):] for n in targets))
        for n in targets:
            self.call(n, "Play")

    def metadata(self):
        """The active player's track, in the types BlueZ accepts."""
        name = self.active()
        meta = self.players[name]["meta"] if name else {}
        title = meta.get("xesam:title", "")
        artist = meta.get("xesam:artist", [])
        if isinstance(artist, str):
            artist = [artist]
        try:
            length = int(meta.get("mpris:length", 0))
        except (TypeError, ValueError):
            length = 0
        return GLib.Variant("a{sv}", {
            "mpris:trackid": GLib.Variant("o", "/org/rice/HeadphoneMedia/track"),
            "mpris:length": GLib.Variant("x", max(0, min(length, 2**63 - 1))),
            "xesam:title": GLib.Variant("s", str(title)),
            "xesam:artist": GLib.Variant("as", [str(a) for a in artist]),
            "xesam:album": GLib.Variant("s", str(meta.get("xesam:album", ""))),
        })

    def position(self):
        name = self.active()
        if not name:
            return 0
        try:
            v = self.bus.call_sync(name, MPRIS_PATH, PROPS_IFACE, "Get", GLib.Variant("(ss)", (PLAYER_IFACE, "Position")),
                                   None, Gio.DBusCallFlags.NONE, 500, None).unpack()[0]
            return max(0, min(int(v), 2**63 - 1))
        except (GLib.Error, TypeError, ValueError):
            return 0


class Service:
    def __init__(self, session_test):
        self.session_test = session_test
        self.session = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        self.bus = self.session if session_test else Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
        self.sent = None
        self.players = Players(self.session, self.changed)
        node = Gio.DBusNodeInfo.new_for_xml(XML)
        self.bus.register_object(OBJ_PATH, node.interfaces[0], self.method, self.get_prop, None)
        self.registered = set()  # adapters we're registered on
        self.transports = {}     # BlueZ audio transport path -> state ("active" = streaming)
        if not session_test:
            Gio.bus_watch_name_on_connection(self.bus, "org.bluez", Gio.BusNameWatcherFlags.NONE,
                                             self.bluez_up, self.bluez_down)
            self.bus.signal_subscribe("org.bluez", "org.freedesktop.DBus.ObjectManager", None, None, None,
                                      Gio.DBusSignalFlags.NONE, self.bluez_objects)
            self.bus.signal_subscribe("org.bluez", PROPS_IFACE, "PropertiesChanged", None,
                                      "org.bluez.MediaTransport1", Gio.DBusSignalFlags.NONE, self.transport_changed)
        log("started;", len(self.players.players), "player(s):",
            ", ".join(n[len(MPRIS_PREFIX):] for n in self.players.players) or "none")

    # --- what BlueZ (the headphones) sees ---------------------------------
    def props(self):
        return {
            "PlaybackStatus": GLib.Variant("s", self.players.status()),
            "LoopStatus": GLib.Variant("s", "None"),
            "Rate": GLib.Variant("d", 1.0),
            "Shuffle": GLib.Variant("b", False),
            "Metadata": self.players.metadata(),
            "Position": GLib.Variant("x", self.players.position()),
            "MinimumRate": GLib.Variant("d", 1.0),
            "MaximumRate": GLib.Variant("d", 1.0),
            "CanGoNext": GLib.Variant("b", True),
            "CanGoPrevious": GLib.Variant("b", True),
            "CanPlay": GLib.Variant("b", True),
            "CanPause": GLib.Variant("b", True),
            "CanSeek": GLib.Variant("b", False),
            "CanControl": GLib.Variant("b", True),
        }

    def get_prop(self, _c, _sender, _path, _iface, prop):
        return self.props()[prop]

    def changed(self):
        if getattr(self, "players", None) is None:  # still starting up
            return
        status = self.players.status()
        meta = self.players.metadata()
        key = (status, meta.print_(False))
        if key == self.sent:
            return
        if self.sent is None or status != self.sent[0]:
            log("status", status)
        self.sent = key
        changed = {"PlaybackStatus": GLib.Variant("s", status), "Metadata": meta,
                   "Position": GLib.Variant("x", self.players.position())}
        self.bus.emit_signal(None, OBJ_PATH, PROPS_IFACE, "PropertiesChanged",
                             GLib.Variant("(sa{sv}as)", (PLAYER_IFACE, changed, [])))

    def method(self, _c, sender, _path, _iface, method, _params, inv):
        p = self.players
        if method in ("Pause", "Stop"):
            p.pause_all("headphones: " + method)
        elif method == "Play":
            p.play("headphones: Play")
        elif method == "PlayPause":
            if p.playing():
                p.pause_all("headphones: PlayPause")
            else:
                p.play("headphones: PlayPause")
        elif method in ("Next", "Previous"):
            name = p.active()
            if name:
                log("headphones:", method, "->", name[len(MPRIS_PREFIX):])
                p.call(name, method)
        inv.return_value(None)

    # --- BlueZ --------------------------------------------------------------
    def managed(self):
        return self.bus.call_sync("org.bluez", "/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects",
                                  None, None, Gio.DBusCallFlags.NONE, 5000, None).unpack()[0]

    def register(self, adapter):
        if adapter in self.registered:
            return
        try:
            self.bus.call_sync("org.bluez", adapter, "org.bluez.Media1", "RegisterPlayer",
                               GLib.Variant("(oa{sv})", (OBJ_PATH, self.props())), None,
                               Gio.DBusCallFlags.NONE, 5000, None)
            self.registered.add(adapter)
            log("registered with BlueZ on", adapter)
        except GLib.Error as e:
            log("RegisterPlayer on", adapter, "failed:", e.message)

    def bluez_up(self, *_a):
        self.registered.clear()
        try:
            objects = self.managed()
        except GLib.Error as e:
            log("BlueZ objects:", e.message)
            return
        for path, ifaces in objects.items():
            if "org.bluez.Media1" in ifaces:
                self.register(path)
            if "org.bluez.MediaTransport1" in ifaces:
                self.transports[path] = ifaces["org.bluez.MediaTransport1"].get("State", "")

    def bluez_down(self, *_a):
        if self.registered:
            log("BlueZ went away")
        self.registered.clear()
        self.transports.clear()

    def bluez_objects(self, _c, _s, _p, _i, signal, params):
        if signal == "InterfacesAdded":
            path, ifaces = params.unpack()
            if "org.bluez.Media1" in ifaces:
                self.register(path)
            if "org.bluez.MediaTransport1" in ifaces:
                self.transports[path] = ifaces["org.bluez.MediaTransport1"].get("State", "")
        elif signal == "InterfacesRemoved":
            path, ifaces = params.unpack()
            if "org.bluez.Media1" in ifaces:
                self.registered.discard(path)
            if "org.bluez.MediaTransport1" in ifaces:
                was = self.transports.pop(path, "")
                # audio was streaming to these headphones and they're gone
                if was == "active":
                    self.players.pause_all("headphones disconnected while playing")

    def transport_changed(self, _c, _s, path, _i, _m, params):
        _iface, changed, _inv = params.unpack()
        if "State" in changed:
            self.transports[path] = changed["State"]


def main():
    Service("--session-test" in sys.argv)
    GLib.MainLoop().run()


if __name__ == "__main__":
    main()
