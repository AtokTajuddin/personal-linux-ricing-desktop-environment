import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Common
import qs.DCommon.Widgets as DCommon

// Windows-style Win+P panel for the Wayfire session.
//
//   dms ipc call displayMode next          Super+P: open on the active mode, again = next card
//   dms ipc call displayMode open hotplug  a monitor was plugged in (display-mode auto): shown
//                                          without taking the keyboard, closes after 8 s
//   dms ipc call displayMode close | cast | apply | state
//
// The layout itself is changed by ~/.local/bin/display-mode (writes [output:*] in wayfire.ini);
// this file only draws the cards and calls it.
Item {
    id: root
    property string pluginId
    property var pluginService

    readonly property var modes: ["internal", "mirror", "extend", "external"]
    readonly property var labels: ["Hanya layar laptop", "Duplikat", "Perluas", "Hanya layar kedua"]
    readonly property var icons: ["laptop", "content_copy", "view_column", "tv"]
    readonly property int castIndex: 4

    property bool shown: false
    property bool loading: false
    property string reason: ""          // "hotplug" or "key"
    property int index: 0               // 0-3 cards, 4 = cast button
    property int pendingSteps: 0        // Super+P presses while "current" was still running
    property var external: null         // monitor name or null
    property string mode: "internal"    // mode the outputs are in now
    readonly property bool grabKeys: shown && reason !== "hotplug"

    // ------------------------------------------------------------------ flow
    function openPanel(why) {
        reason = why;
        if (shown || loading)
            return;
        loading = true;
        pendingSteps = 0;
        currentProc.running = true;
    }

    function loaded(text) {
        loading = false;
        try {
            const st = JSON.parse(text);
            external = st.external || null;
            mode = root.modes.indexOf(st.mode) >= 0 ? st.mode : "internal";
        } catch (e) {
            console.warn("displayMode: bad output from display-mode current:", text);
            external = null;
            mode = "internal";
        }
        index = (root.modes.indexOf(mode) + pendingSteps) % root.modes.length;
        pendingSteps = 0;
        shown = true;
        if (reason === "hotplug")
            autoClose.restart();
    }

    function step(dir) {
        autoClose.stop();
        reason = "key";
        const n = root.modes.length;
        index = index >= n ? (dir > 0 ? 0 : n - 1) : (index + dir + n) % n;
    }

    function apply() {
        if (!shown)
            return;
        if (index === castIndex) {
            cast();
            return;
        }
        if (!external || applyProc.running)
            return;   // nothing to switch to / one change at a time (wayfire.ini is rewritten)
        const m = root.modes[index];
        shown = false;   // close first: the screen this panel is on may go away
        applyProc.command = ["display-mode", m];
        applyProc.running = true;
    }

    function close() {
        autoClose.stop();
        shown = false;
    }

    function cast() {
        close();
        Quickshell.execDetached(["display-cast"]);
    }

    Process {
        id: currentProc
        command: ["display-mode", "current"]
        stdout: StdioCollector {
            onStreamFinished: root.loaded(this.text)
        }
        onExited: (code, status) => {
            if (root.loading)
                root.loaded("");
        }
    }

    Process {
        id: applyProc
        onExited: (code, status) => {
            if (code !== 0)
                console.warn("displayMode: display-mode", applyProc.command[1], "exited with", code);
        }
    }

    Timer {
        id: autoClose
        interval: 8000
        onTriggered: root.close()
    }

    IpcHandler {
        target: "displayMode"

        function next(): string {
            if (root.shown)
                root.step(1);
            else if (root.loading)
                root.pendingSteps += 1;
            else
                root.openPanel("key");
            return "ok";
        }
        function open(why: string): string {
            if (root.shown && why !== "hotplug") {
                autoClose.stop();
                root.reason = "key";
            } else if (!root.shown) {
                root.openPanel(why === "hotplug" ? "hotplug" : "key");
            }
            return "ok";
        }
        function close(): string {
            root.close();
            return "ok";
        }
        function apply(): string {
            root.apply();
            return "ok";
        }
        function cast(): string {
            root.cast();
            return "ok";
        }
        function state(): string {
            return JSON.stringify({
                "shown": root.shown,
                "index": root.index,
                "keyboard": root.grabKeys ? "exclusive" : "none",
                "external": root.external,
                "mode": root.mode
            });
        }
    }

    // ------------------------------------------------------------------ panel
    PanelWindow {
        id: overlay
        visible: root.shown
        screen: {
            const all = Quickshell.screens;
            const want = root.mode === "external" && root.external
                ? all.find(s => s.name === root.external)
                : all.find(s => /^(eDP|LVDS|DSI)/.test(s.name));
            return want || all[0];
        }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "dms:displaymode"
        WlrLayershell.keyboardFocus: root.grabKeys ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        onVisibleChanged: if (visible) panel.forceActiveFocus()

        readonly property int card: 132
        implicitWidth: cards.implicitWidth + 2 * Theme.spacingL
        implicitHeight: column.implicitHeight + 2 * Theme.spacingL

        Rectangle {
            id: panel
            anchors.fill: parent
            radius: Theme.cornerRadius * 2
            color: Qt.rgba(Theme.surfaceContainer.r, Theme.surfaceContainer.g, Theme.surfaceContainer.b, 1.0)
            border.width: 1
            border.color: Qt.rgba(Theme.outline.r, Theme.outline.g, Theme.outline.b, 0.25)

            // hotplug panel: the 8 s countdown restarts while the mouse MOVES over it, so
            // a pointer that just rests where the panel appears does not keep it open
            HoverHandler {
                onPointChanged: if (hovered && autoClose.running) autoClose.restart()
            }

            focus: true
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Right || event.key === Qt.Key_Tab || event.key === Qt.Key_P)
                    root.step(1);
                else if (event.key === Qt.Key_Left || event.key === Qt.Key_Backtab)
                    root.step(-1);
                else if (event.key === Qt.Key_Down)
                    root.index = root.castIndex;
                else if (event.key === Qt.Key_Up && root.index === root.castIndex)
                    root.index = Math.max(0, root.modes.indexOf(root.mode));
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)
                    root.apply();
                else if (event.key === Qt.Key_Escape)
                    root.close();
                event.accepted = true;
            }

            Column {
                id: column
                anchors.centerIn: parent
                spacing: Theme.spacingM

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeLarge
                    font.weight: Font.Medium
                    color: Theme.surfaceText
                    text: root.external ? "Tampilan · " + root.external : "Tampilan"
                }

                Row {
                    id: cards
                    spacing: Theme.spacingM

                    Repeater {
                        model: root.modes.length
                        delegate: Rectangle {
                            id: cardItem
                            required property int index
                            readonly property bool selected: root.index === index
                            readonly property bool active: root.mode === root.modes[index] && !!root.external
                            width: overlay.card
                            height: overlay.card
                            radius: Theme.cornerRadius * 1.5
                            opacity: root.external ? 1 : 0.4
                            color: selected
                                ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.22)
                                : Qt.rgba(Theme.surfaceText.r, Theme.surfaceText.g, Theme.surfaceText.b, 0.05)
                            border.width: selected ? 2 : 0
                            border.color: Theme.primary

                            Column {
                                anchors.centerIn: parent
                                spacing: Theme.spacingS
                                DCommon.DIcon {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    name: root.icons[cardItem.index]
                                    size: 44
                                    color: cardItem.selected ? Theme.primary : Theme.surfaceText
                                    filled: cardItem.active
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: overlay.card - 2 * Theme.spacingS
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.WordWrap
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeMedium
                                    color: Theme.surfaceText
                                    text: root.labels[cardItem.index]
                                }
                            }

                            Rectangle {   // "this is the mode now"
                                visible: cardItem.active
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.margins: Theme.spacingS
                                width: 8; height: 8; radius: 4
                                color: Theme.primary
                            }

                            MouseArea {
                                anchors.fill: parent
                                enabled: !!root.external
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.index = cardItem.index;
                                    root.apply();
                                }
                            }
                        }
                    }
                }

                Text {
                    visible: !root.external
                    anchors.horizontalCenter: parent.horizontalCenter
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeMedium
                    color: Theme.surfaceVariantText
                    text: "Tidak ada monitor eksternal"
                }

                Rectangle {
                    id: castButton
                    readonly property bool selected: root.index === root.castIndex
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: cards.implicitWidth
                    height: castRow.implicitHeight + 2 * Theme.spacingS
                    radius: Theme.cornerRadius
                    color: selected || castMouse.containsMouse
                        ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.18)
                        : "transparent"
                    border.width: selected ? 2 : 0
                    border.color: Theme.primary

                    Row {
                        id: castRow
                        anchors.centerIn: parent
                        spacing: Theme.spacingS
                        DCommon.DIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "cast"
                            size: 22
                            color: Theme.primary
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeMedium
                            color: Theme.surfaceText
                            text: "Sambungkan ke layar nirkabel…"
                        }
                    }

                    MouseArea {
                        id: castMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.cast()
                    }
                }
            }
        }
    }
}
