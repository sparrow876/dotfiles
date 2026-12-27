// Clock: "HH:MM" + "Mon 09 Nov". Updates once a minute (services/Now.qml),
// so it costs nothing while idle. Click -> calendar popup.
import QtQuick
import Quickshell
import qs
import qs.components
import qs.popups
import qs.services

MouseArea {
    id: root
    required property var barWindow
    cursorShape: Qt.PointingHandCursor
    onClicked: Popups.toggle("calendar", barWindow.screen?.name ?? "")
    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight
    hoverEnabled: true

    readonly property var english: Qt.locale("en_GB")

    Row {
        id: row
        spacing: 8
        StyledText {
            text: Qt.formatTime(Now.date, "HH:mm")
            font.weight: Font.Bold
        }
        StyledText {
            text: Now.date.toLocaleDateString(root.english, "ddd dd MMM")
            color: Theme.muted
        }
    }

    Tooltip {
        target: root
        text: Popups.isOpen("calendar", root.barWindow.screen?.name ?? "") ? ""
              : Now.date.toLocaleDateString(root.english, "dddd, d MMMM yyyy")
    }

    CalendarPopup { barWindow: root.barWindow; anchorItem: root }
}
