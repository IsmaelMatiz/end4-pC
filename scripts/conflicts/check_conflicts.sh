#!/usr/bin/env bash
# Prints "<tray_pid>;<notification_daemon_pids>" for ConflictKiller.qml.
# The tray half is only filled in when kded6 actually owns the
# org.kde.StatusNotifierWatcher bus name: kded6 merely being alive is not a
# conflict, since its tray module can be disabled on its own.

dbus_call() {
    busctl --user call org.freedesktop.DBus /org/freedesktop/DBus \
        org.freedesktop.DBus "$@" 2>/dev/null
}

tray_pid=""
owner=$(dbus_call GetNameOwner s org.kde.StatusNotifierWatcher | awk '{gsub(/"/,"",$2); print $2}')
if [ -n "$owner" ]; then
    pid=$(dbus_call GetConnectionUnixProcessID s "$owner" | awk '{print $2}')
    if [ -n "$pid" ] && [ "$(cat "/proc/$pid/comm" 2>/dev/null)" = "kded6" ]; then
        tray_pid="$pid"
    fi
fi

echo "$tray_pid;$(pidof mako dunst)"
