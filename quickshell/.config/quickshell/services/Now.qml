// The time, updated once a minute, for the bar clock and the idle screen.
// SystemClock's timer stands still during suspend, so after waking up it would
// show the old time for up to a minute: hypridle calls refresh() on resume.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    readonly property date date: clock.date

    SystemClock { id: clock; precision: SystemClock.Minutes }

    IpcHandler {
        target: "clock"
        function refresh(): void { clock.enabled = false; clock.enabled = true }
    }
}
