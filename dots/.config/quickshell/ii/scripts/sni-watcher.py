#!/usr/bin/env python3
"""Persistent org.kde.StatusNotifierWatcher daemon for Quickshell.

Decouples the StatusNotifierWatcher D-Bus registry from the Quickshell process
so reloading or cold-restarting Quickshell never drops StatusNotifierWatcher
ownership or flips IsStatusNotifierHostRegistered to false (which causes
Chromium/Electron apps such as QQ, Discord, and SPlayer to permanently destroy
their StatusNotifierItem objects).
"""

from __future__ import annotations

import logging
import signal
import sys
from collections import defaultdict
from typing import Optional

from gi.repository import Gio, GLib

WATCHER_BUS_NAME = "org.kde.StatusNotifierWatcher"
WATCHER_OBJ_PATH = "/StatusNotifierWatcher"
WATCHER_IFACE = "org.kde.StatusNotifierWatcher"
SNI_IFACE = "org.kde.StatusNotifierItem"
DBUS_BUS_NAME = "org.freedesktop.DBus"
DBUS_OBJ_PATH = "/org/freedesktop/DBus"
DBUS_IFACE = "org.freedesktop.DBus"

# Exit code used when another watcher already owns the bus name (configured in
# RestartPreventExitStatus so systemd does not spin-loop into StartLimitBurst).
EXIT_ALREADY_OWNED = 2

INTROSPECTION_XML = """
<node>
  <interface name="org.kde.StatusNotifierWatcher">
    <method name="RegisterStatusNotifierItem">
      <arg name="service" type="s" direction="in"/>
    </method>
    <method name="RegisterStatusNotifierHost">
      <arg name="service" type="s" direction="in"/>
    </method>
    <property name="RegisteredStatusNotifierItems" type="as" access="read"/>
    <property name="IsStatusNotifierHostRegistered" type="b" access="read"/>
    <property name="ProtocolVersion" type="i" access="read"/>
    <signal name="StatusNotifierItemRegistered">
      <arg name="service" type="s"/>
    </signal>
    <signal name="StatusNotifierItemUnregistered">
      <arg name="service" type="s"/>
    </signal>
    <signal name="StatusNotifierHostRegistered"/>
    <signal name="StatusNotifierHostUnregistered"/>
  </interface>
</node>
"""

logging.basicConfig(
    level=logging.INFO,
    format="[sni-watcher] %(levelname)s: %(message)s",
    stream=sys.stderr,
)
log = logging.getLogger("sni-watcher")


class StatusNotifierWatcher:
    def __init__(self, loop: GLib.MainLoop) -> None:
        self.loop = loop
        self.conn: Optional[Gio.DBusConnection] = None
        self.reg_id: int = 0
        self.sub_id: int = 0
        self.acquired: bool = False
        self.exit_code: int = 0
        # Ordered list preserving registration order; item format: "<bus_name><obj_path>"
        self.items: list[str] = []
        # Map item key -> (registered_bus_name, unique_owner)
        self.item_meta: dict[str, tuple[str, str]] = {}
        # Map D-Bus unique/well-known name -> set of item keys owned by that name
        self.owner_to_items: dict[str, set[str]] = defaultdict(set)
        # Map host identifier -> unique sender/owner name
        self.hosts: dict[str, str] = {}
        self.node_info = Gio.DBusNodeInfo.new_for_xml(INTROSPECTION_XML)
        self.iface_info = self.node_info.lookup_interface(WATCHER_IFACE)

    def _get_name_owner(self, name: str) -> Optional[str]:
        if not self.conn or not name:
            return None
        if name.startswith(":"):
            return name
        try:
            res = self.conn.call_sync(
                DBUS_BUS_NAME,
                DBUS_OBJ_PATH,
                DBUS_IFACE,
                "GetNameOwner",
                GLib.Variant("(s)", (name,)),
                GLib.VariantType("(s)"),
                Gio.DBusCallFlags.NONE,
                1000,
                None,
            )
            return res.unpack()[0]
        except GLib.Error as err:
            log.debug("GetNameOwner failed for %s: %s", name, err)
            return None

    def _parse_item_spec(self, sender: str, service: str) -> Optional[tuple[str, str]]:
        spec = service.strip()
        if not spec:
            return None
        if spec.startswith("/"):
            bus_name = sender
            obj_path = spec
        elif "/" in spec:
            bus_name, rest = spec.split("/", 1)
            obj_path = "/" + rest
        else:
            bus_name = spec
            obj_path = "/StatusNotifierItem"

        if not bus_name or not obj_path.startswith("/"):
            return None
        return bus_name, obj_path

    def _register_item(
        self, bus_name: str, obj_path: str, known_owner: Optional[str] = None
    ) -> bool:
        key = f"{bus_name}{obj_path}"
        if key in self.items:
            return False

        unique_owner = known_owner or self._get_name_owner(bus_name)
        if not unique_owner:
            log.warning("Rejecting item %s: bus name %s has no active owner", key, bus_name)
            return False

        self.items.append(key)
        self.item_meta[key] = (bus_name, unique_owner)
        self.owner_to_items[bus_name].add(key)
        self.owner_to_items[unique_owner].add(key)
        log.info("Registered item: %s (owner=%s)", key, unique_owner)
        self._emit_item_signal("StatusNotifierItemRegistered", key)
        self._emit_items_changed()
        return True

    def _unregister_item(self, key: str) -> None:
        if key not in self.items:
            return
        self.items.remove(key)
        meta = self.item_meta.pop(key, None)
        if meta:
            bus_name, unique_owner = meta
            for name in (bus_name, unique_owner):
                s = self.owner_to_items.get(name)
                if s is not None:
                    s.discard(key)
                    if not s:
                        del self.owner_to_items[name]
        log.info("Unregistered item: %s", key)
        self._emit_item_signal("StatusNotifierItemUnregistered", key)
        self._emit_items_changed()

    def _emit_item_signal(self, signal_name: str, key: str) -> None:
        if not self.conn:
            return
        try:
            self.conn.emit_signal(
                None,
                WATCHER_OBJ_PATH,
                WATCHER_IFACE,
                signal_name,
                GLib.Variant("(s)", (key,)),
            )
        except GLib.Error as err:
            log.warning("Failed to emit %s(%s): %s", signal_name, key, err)

    def _emit_items_changed(self) -> None:
        if not self.conn:
            return
        try:
            changed = GLib.Variant(
                "(sa{sv}as)",
                (
                    WATCHER_IFACE,
                    {"RegisteredStatusNotifierItems": GLib.Variant("as", self.items)},
                    [],
                ),
            )
            self.conn.emit_signal(
                None,
                WATCHER_OBJ_PATH,
                "org.freedesktop.DBus.Properties",
                "PropertiesChanged",
                changed,
            )
        except GLib.Error as err:
            log.warning("Failed to emit PropertiesChanged: %s", err)

    def _on_method_call(
        self,
        connection: Gio.DBusConnection,
        sender: str,
        object_path: str,
        interface_name: str,
        method_name: str,
        parameters: GLib.Variant,
        invocation: Gio.DBusMethodInvocation,
    ) -> None:
        if method_name == "RegisterStatusNotifierItem":
            (service,) = parameters.unpack()
            parsed = self._parse_item_spec(sender, service)
            if not parsed:
                log.warning("Invalid RegisterStatusNotifierItem argument %r from %s", service, sender)
                invocation.return_dbus_error(
                    "org.freedesktop.DBus.Error.InvalidArgs",
                    f"Invalid StatusNotifierItem service: {service}",
                )
                return
            bus_name, obj_path = parsed
            known_owner = sender if bus_name == sender else None
            self._register_item(bus_name, obj_path, known_owner=known_owner)
            invocation.return_value(None)
            return

        if method_name == "RegisterStatusNotifierHost":
            (service,) = parameters.unpack()
            host_name = service.strip() or sender
            host_owner = self._get_name_owner(host_name) or sender
            if host_name not in self.hosts:
                self.hosts[host_name] = host_owner
                log.info("Registered host: %s (owner=%s, total=%d)", host_name, host_owner, len(self.hosts))
                try:
                    connection.emit_signal(
                        None,
                        WATCHER_OBJ_PATH,
                        WATCHER_IFACE,
                        "StatusNotifierHostRegistered",
                        None,
                    )
                except GLib.Error as err:
                    log.warning("Failed to emit StatusNotifierHostRegistered: %s", err)
            invocation.return_value(None)
            return

        invocation.return_dbus_error(
            "org.freedesktop.DBus.Error.UnknownMethod",
            f"Unknown method: {method_name}",
        )

    def _on_get_property(
        self,
        connection: Gio.DBusConnection,
        sender: str,
        object_path: str,
        interface_name: str,
        property_name: str,
    ) -> Optional[GLib.Variant]:
        if property_name == "RegisteredStatusNotifierItems":
            return GLib.Variant("as", self.items)
        if property_name == "IsStatusNotifierHostRegistered":
            # Always keep true so Chromium/Electron clients never destroy their
            # StatusNotifierItem interfaces while Quickshell restarts.
            return GLib.Variant("b", True)
        if property_name == "ProtocolVersion":
            return GLib.Variant("i", 0)
        return None

    def _on_name_owner_changed(
        self,
        connection: Gio.DBusConnection,
        sender_name: str,
        object_path: str,
        interface_name: str,
        signal_name: str,
        parameters: GLib.Variant,
    ) -> None:
        name, old_owner, new_owner = parameters.unpack()

        # Well-known name ownership handoff: rebind existing items/hosts to the new unique owner
        # so the previous owner exiting later will not unregister the new owner's entry.
        if old_owner and new_owner:
            if name in self.owner_to_items:
                for key in list(self.owner_to_items[name]):
                    meta = self.item_meta.get(key)
                    if meta and meta[0] == name and meta[1] == old_owner:
                        self.item_meta[key] = (name, new_owner)
                        old_set = self.owner_to_items.get(old_owner)
                        if old_set is not None:
                            old_set.discard(key)
                            if not old_set:
                                del self.owner_to_items[old_owner]
                        self.owner_to_items[new_owner].add(key)
            for host_key, host_owner in list(self.hosts.items()):
                if host_key == name and host_owner == old_owner:
                    self.hosts[host_key] = new_owner
            return

        if new_owner:
            return

        # Clean up hosts matching either the registered host name or its unique connection owner.
        stale_hosts = [
            host_key
            for host_key, host_owner in self.hosts.items()
            if host_key == name or host_owner == name
        ]
        for host_key in stale_hosts:
            del self.hosts[host_key]
            log.info(
                "Host disconnected: %s (remaining=%d, keeping watcher alive)",
                host_key,
                len(self.hosts),
            )

        affected = list(self.owner_to_items.get(name, ()))
        for key in affected:
            self._unregister_item(key)

    def _on_probe_finished(
        self,
        connection: Gio.DBusConnection,
        res: Gio.AsyncResult,
        target: tuple[str, str],
    ) -> None:
        bus_name, obj_path = target
        try:
            variant = connection.call_finish(res)
            props = variant.unpack()[0]
            if isinstance(props, dict) and ("Id" in props or "Status" in props):
                self._register_item(bus_name, obj_path)
        except GLib.Error as err:
            log.debug("Startup SNI probe failed for %s%s: %s", bus_name, obj_path, err)

    def _on_list_names_finished(
        self,
        connection: Gio.DBusConnection,
        res: Gio.AsyncResult,
        _user_data: object,
    ) -> None:
        try:
            names = connection.call_finish(res).unpack()[0]
        except GLib.Error as err:
            log.warning("ListNames failed during startup discovery: %s", err)
            return

        for name in names:
            if name.startswith("org.kde.StatusNotifierItem-"):
                connection.call(
                    name,
                    "/StatusNotifierItem",
                    "org.freedesktop.DBus.Properties",
                    "GetAll",
                    GLib.Variant("(s)", (SNI_IFACE,)),
                    GLib.VariantType("(a{sv})"),
                    Gio.DBusCallFlags.NONE,
                    400,
                    None,
                    self._on_probe_finished,
                    (name, "/StatusNotifierItem"),
                )

    def _discover_existing_items_async(self) -> None:
        """Asynchronously adopt already-running well-known StatusNotifierItem services."""
        if not self.conn:
            return
        self.conn.call(
            DBUS_BUS_NAME,
            DBUS_OBJ_PATH,
            DBUS_IFACE,
            "ListNames",
            None,
            GLib.VariantType("(as)"),
            Gio.DBusCallFlags.NONE,
            1000,
            None,
            self._on_list_names_finished,
            None,
        )

    def on_bus_acquired(self, connection: Gio.DBusConnection, name: str) -> None:
        self.conn = connection
        self.reg_id = connection.register_object(
            WATCHER_OBJ_PATH,
            self.iface_info,
            self._on_method_call,
            self._on_get_property,
            None,
        )
        self.sub_id = connection.signal_subscribe(
            DBUS_BUS_NAME,
            DBUS_IFACE,
            "NameOwnerChanged",
            DBUS_OBJ_PATH,
            None,
            Gio.DBusSignalFlags.NONE,
            self._on_name_owner_changed,
        )

    def on_name_acquired(self, connection: Gio.DBusConnection, name: str) -> None:
        self.acquired = True
        log.info("Acquired %s", name)
        self._discover_existing_items_async()

    def on_name_lost(self, connection: Optional[Gio.DBusConnection], name: str) -> None:
        if connection is None:
            log.error("Failed to connect to session D-Bus")
            self.exit_code = 1
        elif self.acquired:
            log.warning("Lost ownership of %s; shutting down", name)
            self.exit_code = 1
        else:
            owner = self._get_name_owner(name)
            log.warning(
                "Another StatusNotifierWatcher already owns %s (owner=%s); exiting cleanly",
                name,
                owner,
            )
            self.exit_code = EXIT_ALREADY_OWNED
        self.loop.quit()

    def cleanup(self) -> None:
        if not self.conn:
            return
        if self.sub_id:
            self.conn.signal_unsubscribe(self.sub_id)
            self.sub_id = 0
        if self.reg_id:
            self.conn.unregister_object(self.reg_id)
            self.reg_id = 0


def main() -> int:
    loop = GLib.MainLoop()
    watcher = StatusNotifierWatcher(loop)

    def _handle_stop(signum: int) -> bool:
        log.info("Received signal %d, shutting down", signum)
        watcher.exit_code = 0
        loop.quit()
        return GLib.SOURCE_REMOVE

    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, _handle_stop, signal.SIGTERM)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, _handle_stop, signal.SIGINT)

    owner_id = Gio.bus_own_name(
        Gio.BusType.SESSION,
        WATCHER_BUS_NAME,
        Gio.BusNameOwnerFlags.NONE,
        watcher.on_bus_acquired,
        watcher.on_name_acquired,
        watcher.on_name_lost,
    )
    try:
        loop.run()
    finally:
        watcher.cleanup()
        Gio.bus_unown_name(owner_id)
    return watcher.exit_code


if __name__ == "__main__":
    sys.exit(main())
