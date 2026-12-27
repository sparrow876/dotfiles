// Screen recording with gpu-screen-recorder. It captures and encodes on the GPU
// that drives the screen, i.e. the Intel iGPU's hardware encoder (Quick Sync):
// near-zero CPU, and the RTX 3050 can stay asleep. NVENC would only be used if
// the NVIDIA card drove the display (not the setup chosen here).
//   ALT + R          start/stop recording the focused monitor
//   ALT + SHIFT + R  start/stop recording a selected region
//   ALT + CTRL + R   replay mode off -> turn it on; on -> save the last 60 s
//   ALT + CTRL + SHIFT + R  turn replay mode on / off
// Desktop audio always; microphone optional (bar indicator right-click menu).
// Files: ~/Videos/Recordings. On save: notification with Open + Open folder.
// The recorder itself is run by recorder.sh, which outlives a shell reload: it
// finishes the file and sends the "saved" / "failed" notifications.
//   qs ipc call recorder toggleFull|toggleRegion|replay|toggleReplay|toggleMic|status
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs

Singleton {
    id: root

    readonly property string dir: Quickshell.env("HOME") + "/Videos/Recordings"
    readonly property string runner: Quickshell.shellPath("services/recorder.sh")

    property bool recording: false
    // The microphone switch survives a shell reload
    PersistentProperties {
        id: persist
        reloadableId: "recorderMic"
        property bool mic: false
    }
    property alias mic: persist.mic
    property bool replay: false                  // replay buffer running
    property string file: ""
    property real startedAt: 0
    property int elapsed: 0                       // seconds

    readonly property string audio: mic ? "default_output|default_input" : "default_output"
    function monitor() { return Hyprland.focusedMonitor?.name ?? "screen" }
    function hex(c) { return c.toString().substring(1, 7) }   // "#rrggbb" -> "rrggbb"
    function stamp() { return Qt.formatDateTime(new Date(), "yyyy-MM-dd_HH-mm-ss") }   // local time

    // --- normal recording ------------------------------------------------------
    function toggleFull() {
        selector.running = false     // drop a region selection still waiting
        recording ? stop() : start(["-w", monitor()])
    }
    function toggleRegion() {
        if (recording) { stop(); return }
        // setting running again on a running Process queues a second run
        if (!selector.running) selector.running = true
    }
    function start(captureArgs) {
        if (rec.running) return      // same: it would start again after stop
        file = `${dir}/${stamp()}.mp4`
        // (setpriv: if Quickshell crashes, the recording ends too, properly)
        rec.command = ["setpriv", "--pdeathsig", "INT", runner, "record", file].concat(captureArgs, [
            "-f", "60", "-a", audio, "-c", "mp4", "-q", "very_high", "-o", file])
        rec.running = true
    }
    function stop() { if (rec.running) rec.signal(2) }   // SIGINT: finish the file cleanly

    // slurp first reads preset regions from stdin until it closes. Quickshell
    // keeps a child's stdin open, so without </dev/null it waits forever and
    // never shows the selection.
    Process {
        id: selector
        command: ["sh", "-c", 'exec slurp "$@" </dev/null', "slurp", "-f", "%wx%h+%x+%y", "-d",
                  "-b", root.hex(Theme.base) + "66", "-c", root.hex(Theme.lightBlue) + "ff",
                  "-s", root.hex(Theme.lightBlue) + "22", "-w", "2"]
        stdout: StdioCollector {
            onStreamFinished: {
                const g = text.trim()
                if (/^\d+x\d+\+-?\d+\+-?\d+$/.test(g)) root.start(["-w", "region", "-region", g])
            }
        }
    }

    Process {
        id: rec
        onStarted: {
            root.recording = true
            root.startedAt = Date.now()
            root.elapsed = 0
        }
        onExited: root.recording = false
    }
    Timer {
        running: root.recording
        interval: 1000
        repeat: true
        onTriggered: root.elapsed = Math.round((Date.now() - root.startedAt) / 1000)
    }

    // --- replay buffer (last 60 s kept in RAM) ----------------------------------
    function toggleReplay() {
        if (replayProc.running) {
            replayProc.signal(2)
            return
        }
        replayProc.command = ["setpriv", "--pdeathsig", "INT", runner, "replay", dir, "-w", monitor(), "-f", "60", "-a", audio,
                              "-c", "mp4", "-q", "very_high", "-r", "60", "-replay-storage", "ram", "-o", dir]
        replayProc.running = true
    }
    // ALT + CTRL + R: save if running, otherwise start replay mode
    function replayKey() {
        if (!replayProc.running) {
            toggleReplay()        // "Replay mode on" is announced once it really started
        } else {
            replayProc.signal(10)   // SIGUSR1: save the buffer
        }
    }
    Process {
        id: replayProc
        onRunningChanged: root.replay = running
        onStarted: Quickshell.execDetached(["notify-send", "-a", "Screen recording", "-i", "media-record",
            "Replay mode on", "The last 60 s are kept in memory. ALT + CTRL + R saves them."])
    }

    function toggleMic() { mic = !mic }

    // A Quickshell reload (config edit) kills child processes outright.
    // recorder.sh notices and ends the recording / replay mode properly.

    IpcHandler {
        target: "recorder"
        function toggleFull(): void { root.toggleFull() }
        function toggleRegion(): void { root.toggleRegion() }
        function replay(): void { root.replayKey() }
        function toggleReplay(): void { root.toggleReplay() }
        function toggleMic(): void { root.toggleMic() }
        function status(): string { return `recording=${root.recording} elapsed=${root.elapsed} replay=${root.replay} mic=${root.mic} file=${root.file}` }
    }
}
