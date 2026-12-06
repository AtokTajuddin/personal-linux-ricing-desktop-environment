import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import qs.Common

// macOS / Plasma style Alt+Tab. Wayfire's own switcher spins every window in a 3D
// carousel; here a strip of app icons appears in the middle of the screen, the windows
// do not move, and releasing Alt brings only the selected window forward.
//
//   dms ipc call altTab next | prev | cancel
//
// Bind next to <alt> KEY_TAB and prev to <alt> <shift> KEY_TAB in the compositor.
// Order is most-recently-used: one quick Alt+Tab goes back to the previous window.
//
// On Wayfire the window list and focusing go through its IPC (helper.py), because
// Wayfire ignores foreign-toplevel activation and its focus timestamps give the true
// MRU order. Elsewhere the Wayland toplevel list and activate() are used.
Item {
    id: root
    property string pluginId
    property var pluginService

    readonly property string helper: String(Qt.resolvedUrl("helper.py")).replace(/^file:\/\//, "")
    readonly property bool wayfire: (Quickshell.env("WAYFIRE_SOCKET") || "") !== ""

    // ------------------------------------------------------------------ state
    // items: [{ appId, title, minimized, viewId (Wayfire) | toplevel (generic) }]
    property var items: []
    property int index: 0
    property bool active: false
    property bool ready: false         // items loaded
    property bool shown: false         // overlay visible (delayed, so quick taps don't flash)
    property int pendingSteps: 0       // Tab presses before the list arrived
    property bool commitWhenReady: false
    property real lastIpcStep: 0
    property real lastKeyStep: 0
    property var mru: []               // generic mode: toplevels, most recent first

    readonly property var selected: active && ready && items.length ? items[index] : null

    function isShell(appId) {
        return Paths.isDmsAppId(appId || "");
    }

    // ------------------------------------------------------------------ flow
    function step(dir, viaKey) {
        const now = Date.now();
        if (!active) {
            active = true;
            ready = false;
            items = [];
            pendingSteps = dir;
            commitWhenReady = false;
            lastIpcStep = now;
            send("watch");
            showDelay.restart();
            if (wayfire)
                send("list");
            else
                load(genericItems());
            return;
        }
        // The compositor binding and the overlay's own key handler can both see one Tab
        // press; count it once.
        if (viaKey) {
            if (now - lastIpcStep < 100)
                return;
            lastKeyStep = now;
        } else {
            if (now - lastKeyStep < 100)
                return;
            lastIpcStep = now;
        }
        if (!ready) {
            pendingSteps += dir;
            return;
        }
        index = (index + dir + items.length) % items.length;
    }

    function load(list) {
        if (!active)
            return;
        items = list.filter(it => !isShell(it.appId));
        if (items.length === 0) {
            finish(false);
            return;
        }
        const n = items.length;
        index = n > 1 ? ((pendingSteps % n) + n) % n : 0;
        ready = true;
        if (commitWhenReady)
            finish(true);
    }

    function finish(activate) {
        if (!active)
            return;
        if (activate && !ready) {
            // Alt was released before the window list arrived (a quick tap).
            commitWhenReady = true;
            return;
        }
        const it = activate ? selected : null;
        const wasShown = overlay.visible;
        active = false;
        ready = false;
        shown = false;
        showDelay.stop();
        send("unwatch");
        items = [];
        pending = it;
        if (!it)
            return;
        if (wasShown)
            activateLater.restart();
        else
            activatePending();
    }

    // When the overlay was visible, activate only after it has unmapped: a layer surface
    // holding keyboard focus hands focus back to the last window when it goes away.
    property var pending: null
    function activatePending() {
        const it = pending;
        pending = null;
        if (!it)
            return;
        if (it.viewId !== undefined)
            send("focus " + it.viewId);
        else if (it.toplevel && (ToplevelManager.toplevels?.values || []).indexOf(it.toplevel) >= 0)
            it.toplevel.activate();
    }
    Timer {
        id: activateLater
        interval: 30
        onTriggered: root.activatePending()
    }

    // A quick Alt+Tab tap switches without the strip ever appearing.
    Timer {
        id: showDelay
        interval: 75
        onTriggered: root.shown = root.active
    }

    // ------------------------------------------------------------------ helper
    // One long-running helper (no process start per key press). Restarted if it dies.
    function send(line) {
        if (helperProc.running)
            helperProc.write(line + "\n");
    }

    Process {
        id: helperProc
        running: true
        stdinEnabled: true
        command: ["python3", root.helper, "serve"]
        stdout: SplitParser {
            onRead: line => {
                if (line === "released") {
                    root.finish(true);
                } else if (line === "timeout") {
                    root.finish(false);
                } else if (line.startsWith("list ")) {
                    let list = null;
                    try {
                        list = JSON.parse(line.slice(5));
                    } catch (e) {}
                    root.load(list ? list.map(v => ({
                        "viewId": v.id,
                        "appId": v.appId,
                        "title": v.title,
                        "minimized": v.minimized
                    })) : root.genericItems());
                }
                // "nokbd" (no access to /dev/input): rely on the overlay's own Alt release
            }
        }
        onExited: restartHelper.restart()
    }

    Timer {
        id: restartHelper
        interval: 1000
        onTriggered: helperProc.running = true
    }

    // ------------------------------------------------------------------ generic MRU
    function touch(t) {
        if (!t || isShell(t.appId))
            return;
        mru = [t].concat(mru.filter(x => x !== t));
    }

    function genericItems() {
        const live = (ToplevelManager.toplevels?.values || []).filter(t => t && !isShell(t.appId));
        const known = mru.filter(t => live.indexOf(t) >= 0);
        let list = known.concat(live.filter(t => known.indexOf(t) < 0));
        const a = ToplevelManager.activeToplevel;
        if (a && list.indexOf(a) > 0)
            list = [a].concat(list.filter(t => t !== a));
        return list.map(t => ({
            "toplevel": t,
            "appId": t.appId,
            "title": t.title,
            "minimized": t.minimized
        }));
    }

    Connections {
        target: root.wayfire ? null : ToplevelManager
        function onActiveToplevelChanged() {
            root.touch(ToplevelManager.activeToplevel);
        }
    }

    Instantiator {
        model: root.wayfire ? null : ToplevelManager.toplevels
        delegate: Connections {
            required property var modelData
            target: modelData
            function onActivatedChanged() {
                if (modelData.activated)
                    root.touch(modelData);
            }
        }
        onObjectRemoved: (index, object) => root.mru = root.mru.filter(t => t !== object.modelData)
    }

    Component.onCompleted: {
        if (!wayfire)
            touch(ToplevelManager.activeToplevel);
    }

    IpcHandler {
        target: "altTab"

        function next(): string {
            root.step(1, false);
            return "ok";
        }
        function prev(): string {
            root.step(-1, false);
            return "ok";
        }
        function cancel(): string {
            root.finish(false);
            return "ok";
        }
    }

    // ------------------------------------------------------------------ overlay
    PanelWindow {
        id: overlay
        visible: root.shown && root.ready
        screen: {
            const t = ToplevelManager.activeToplevel;
            const s = t && t.screens && t.screens.length ? t.screens[0] : null;
            return s || Quickshell.screens[0];
        }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "dms:alttab"
        WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        onVisibleChanged: if (visible) panel.forceActiveFocus()

        readonly property int cell: 96
        readonly property int iconSize: 64
        readonly property int maxWidth: Math.round((screen ? screen.width : 1920) * 0.8)
        implicitWidth: Math.min(strip.contentWidth, maxWidth) + 2 * Theme.spacingL
        implicitHeight: cell + title.implicitHeight + 3 * Theme.spacingM

        Rectangle {
            id: panel
            anchors.fill: parent
            radius: Theme.cornerRadius * 2
            color: Qt.rgba(Theme.surfaceContainer.r, Theme.surfaceContainer.g, Theme.surfaceContainer.b, 0.94)
            border.width: 1
            border.color: Qt.rgba(Theme.outline.r, Theme.outline.g, Theme.outline.b, 0.25)

            focus: true
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Tab || event.key === Qt.Key_Right)
                    root.step(1, true);
                else if (event.key === Qt.Key_Backtab || event.key === Qt.Key_Left)
                    root.step(-1, true);
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                    root.finish(true);
                else if (event.key === Qt.Key_Escape)
                    root.finish(false);
                event.accepted = true;
            }
            Keys.onReleased: event => {
                if (event.key === Qt.Key_Alt || event.key === Qt.Key_AltGr)
                    root.finish(true);
            }

            ListView {
                id: strip
                anchors.top: parent.top
                anchors.topMargin: Theme.spacingM
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(contentWidth, overlay.maxWidth)
                height: overlay.cell
                orientation: ListView.Horizontal
                interactive: false
                model: root.items
                currentIndex: root.index
                highlightMoveDuration: 0
                highlightFollowsCurrentItem: true
                preferredHighlightBegin: width / 2 - overlay.cell / 2
                preferredHighlightEnd: width / 2 + overlay.cell / 2
                highlightRangeMode: contentWidth > width ? ListView.ApplyRange : ListView.NoHighlightRange

                highlight: Rectangle {
                    radius: Theme.cornerRadius * 1.5
                    color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.22)
                    border.width: 2
                    border.color: Theme.primary
                }

                delegate: Item {
                    id: cellItem
                    required property var modelData
                    required property int index
                    width: overlay.cell
                    height: overlay.cell

                    readonly property var entry: DesktopEntries.heuristicLookup(modelData.appId || "")
                    readonly property string icon: Paths.getAppIcon(modelData.appId || "", entry)
                        || Quickshell.iconPath("application-x-executable", "image-missing")

                    IconImage {
                        anchors.centerIn: parent
                        implicitSize: overlay.iconSize
                        source: cellItem.icon
                        opacity: cellItem.modelData.minimized ? 0.55 : 1
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            root.index = cellItem.index;
                            root.finish(true);
                        }
                    }
                }
            }

            Text {
                id: title
                anchors.top: strip.bottom
                anchors.topMargin: Theme.spacingM
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, overlay.maxWidth)
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeMedium
                color: Theme.surfaceText
                text: {
                    const it = root.selected;
                    if (!it)
                        return "";
                    const entry = DesktopEntries.heuristicLookup(it.appId || "");
                    const app = entry && entry.name ? entry.name : (it.appId || "");
                    const name = it.title && it.title !== app ? app + " — " + it.title : app;
                    return it.minimized ? name + "  (minimized)" : name;
                }
            }
        }
    }
}
