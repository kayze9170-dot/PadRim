pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
    id: win
    required property var backend
    width: 1200
    height: 780
    minimumWidth: 680
    minimumHeight: 500
    title: "PadRim"
    property bool startHidden: false
    visible: !startHidden
    property var systemTheme: ({})
    property string themePreference: "system"
    property bool english: false

    function tr(text) {
        return english ? backend.englishText(text) : text;
    }
    readonly property url brandIcon: Qt.resolvedUrl(light ? "assets/padrim-light.png" : "assets/padrim.png")
    readonly property bool light: (themePreference === "system" ? systemTheme.mode : themePreference) === "light"

    color: light ? "#f6f6f6" : "#101010"
    readonly property color ink: light ? "#161616" : "#f5f5f5"
    readonly property color dim: light ? "#585858" : "#aaa"
    readonly property color line: light ? "#dedede" : "#2d2d2d"
    readonly property color panel: light ? "#ffffff" : "#191919"
    readonly property color fieldColor: light ? "#efefef" : "#202020"
    readonly property color accent: light ? "#242424" : "#e8e8e8"
    readonly property color success: light ? "#306652" : "#8fb9a8"
    readonly property color danger: light ? "#982929" : "#e38d8d"
    readonly property var hues: [success, light ? "#865608" : "#d4b47c", light ? "#365b86" : "#91a7c4", light ? "#545454" : "#b8b8b8"]
    readonly property bool compact: width < 1120 || height < 740
    readonly property bool narrow: width < 960
    readonly property int gutter: compact ? 16 : 28
    readonly property int inset: compact ? 14 : 20
    readonly property color selectedColor: hues[side]
    readonly property var order: [3, 1, 0, 2]
    readonly property var pages: [tr("Обзор"), tr("Жесты"), tr("Диагностика"), tr("Настройки")]
    readonly property var device: devices[deviceIndex]
    readonly property string connection: connecting ? tr("Подключение…") : online ? tr("Подключён") : devices.length ? tr("Нет связи") : tr("Нет тачпада")
    property int page: 0
    property int hoverSide: -1
    // Qt.styleHints is exposed as QObject in the QML type metadata.
    readonly property var hints: Qt.styleHints
    readonly property bool motion: hints.accessibility.motionPreference !== Qt.ReducedMotion
    function openZone(index) {
        side = index;
        page = 1;
        (scroll.contentItem as Flickable).contentY = 0;
        edgeChoice.forceActiveFocus(Qt.TabFocusReason);

    }
    onPageChanged: {
        body.contentY = 0;
        hoverSide = -1;
        if (motion)
            reveal.restart();
    }
    readonly property var sides: ["right", "left", "bottom", "top"]
    readonly property var names: [win.tr("Правый край"), win.tr("Левый край"), win.tr("Нижний край"), win.tr("Верхний край")]
    readonly property var actions: ["off", "volume", "brightness", "tracks", "pause", "next", "previous", "mic", "appVolume"]
    readonly property var titles: [win.tr("Отключено"), win.tr("Громкость"), win.tr("Яркость"), win.tr("Переключение треков"), win.tr("Пуск / пауза"), win.tr("Следующий трек"), win.tr("Предыдущий трек"), win.tr("Микрофон"), win.tr("Громкость приложения")]
    property var devices: []
    property int deviceIndex: -1
    property var config: backend.initial()
    property int side: 0
    property bool showCorners: false
    property bool showRecognition: false
    property int segmentIndex: -1
    onSideChanged: segmentIndex = -1
    property var edgeSettings: config.zones[sides[side]]
    property var zone: segmentIndex >= 0 && edgeSettings.segments && edgeSettings.segments[segmentIndex]
        ? Object.assign({}, edgeSettings, edgeSettings.segments[segmentIndex]) : edgeSettings
    readonly property var icons: ["off", "volume", "sun", "tracks", "pause", "tracks", "tracks", "volume", "volume"]
    property bool connecting: true
    font.family: Qt.platform.os === "windows" ? "Segoe UI" : "Adwaita Sans"
    property bool analog: [zone.action, zone.reverseAction, zone.secondAction, zone.secondReverse].some(a => ["volume", "brightness", "appVolume"].includes(a))
    property bool control: false
    property bool online: false
    property bool dirty: false
    property bool autoStart: false
    property bool runInBackground: false
    property bool saving: false
    property var pendingSave
    onClosing: event => {
        if (saving) {
            event.accepted = false;
        } else if (backend.keepRunning()) {
            event.accepted = false;
            debounce.stop();
            hide();
        }
    }
    property string errorText: ""
    property string saveError: ""
    property string notice: ""
    property var reading: ({
            points: [],
            status: "Ожидание касания",
            edge: "",
            result: ""
        })
    property var trails: []
    palette.window: color
    palette.windowText: ink
    palette.text: ink
    palette.button: panel
    palette.buttonText: ink
    palette.base: panel
    palette.highlight: accent
    palette.highlightedText: color
    font.pixelSize: 14
    function restart() {
        debounce.stop();
        connecting = true;
        online = false;
        errorText = "";
        trails = [];
        reading = {
            points: [],
            status: "Ожидание касания",
            edge: "",
            result: ""
        };
        trace.requestPaint();
        backend.start(deviceIndex, JSON.stringify(config), control);
    }
    function scan(initial = false) {
        let selected = devices[deviceIndex];
        devices = backend.scan();
        let next = -1;
        if (initial) {
            if (config.identity) {
                const matches = devices.filter(d => d.identity === config.identity);
                if (matches.length === 1)
                    next = devices.indexOf(matches[0]);
            } else if (config.path) {
                next = devices.findIndex(d => d.path === config.path);
            } else if (devices.length === 1) {
                next = 0;
            }
        } else if (selected) {
            next = devices.findIndex(d => d.identity === selected.identity && d.instance === selected.instance);
        }
        if (next < 0)
            control = false;
        deviceIndex = next;
        restart();
    }
    function resumeDiagnostics() {
        control = false;
        scan(deviceIndex < 0);
    }
    function edit(key, value) {
        let copy = JSON.parse(JSON.stringify(config));
        if (segmentIndex >= 0 && ["action", "reverseAction"].includes(key))
            copy.zones[sides[side]].segments[segmentIndex][key] = value;
        else
            copy.zones[sides[side]][key] = value;
        config = copy;
        changedSettings();
    }
    function updateSegments(items, selected) {
        let copy = JSON.parse(JSON.stringify(config));
        copy.zones[sides[side]].segments = items;
        config = copy;
        segmentIndex = selected;
        changedSettings();
    }
    function addSegment() {
        let items = JSON.parse(JSON.stringify(edgeSettings.segments || []));
        if (!items.length) {
            items = [
                {start: 0, end: 50, action: edgeSettings.action, reverseAction: edgeSettings.reverseAction},
                {start: 50, end: 100, action: edgeSettings.secondAction === "same" ? edgeSettings.action : edgeSettings.secondAction,
                    reverseAction: edgeSettings.secondAction === "same" ? edgeSettings.reverseAction : edgeSettings.secondReverse}
            ];
            updateSegments(items, 1);
            return;
        }
        if (items.length >= 12) return;
        let index = segmentIndex >= 0 ? segmentIndex : items.reduce((best, item, i) =>
            item.end - item.start > items[best].end - items[best].start ? i : best, 0);
        let item = items[index];
        if (item.end - item.start < 10) return;
        let split = Math.round((item.start + item.end) / 2);
        let next = Object.assign({}, item, {start: split});
        item.end = split;
        items.splice(index + 1, 0, next);
        updateSegments(items, index + 1);
    }
    function moveSegment(index, kind, position, origin) {
        let items = JSON.parse(JSON.stringify(edgeSettings.segments));
        let item = items[index];
        let low = index ? items[index - 1].end : 0;
        let high = index + 1 < items.length ? items[index + 1].start : 100;
        if (kind === "start")
            item.start = Math.max(low, Math.min(item.end - 5, Math.round(position)));
        else if (kind === "end")
            item.end = Math.min(high, Math.max(item.start + 5, Math.round(position)));
        else {
            let length = origin.end - origin.start;
            item.start = Math.max(low, Math.min(high - length, Math.round(origin.start + position)));
            item.end = item.start + length;
        }
        updateSegments(items, index);
    }
    function changedSettings() {
        dirty = true;
        notice = "";
        if (control) {
            control = false;
            backend.close();
        }
        debounce.restart();
    }
    function apply() {
        if (saving)
            return;
        saveError = "";
        pendingSave = Object.assign({}, config, {
            path: devices[deviceIndex]?.path || config.path || "",
            identity: devices[deviceIndex]?.identity || config.identity || "",
            background: runInBackground
        });
        feedback.stop();
        saving = true;
        notice = "Сохранение…";
        backend.apply(JSON.stringify(pendingSave), autoStart);
    }
    Component.onCompleted: {
        english = backend.loadLanguage() === "en";
        themePreference = backend.loadThemePreference();
        backend.refresh_theme();
        config = backend.load();
        autoStart = backend.startupEnabled();
        runInBackground = config.background === undefined
            ? backend.supportsLinuxOptions() && autoStart : config.background;
        notice = config.warning || "";
        if (!startHidden)
            scan(true);
    }
    Timer {
        id: feedback
        interval: 2500
        onTriggered: win.notice = ""
    }
    Timer {
        id: debounce
        interval: 160
        onTriggered: win.restart()
    }
    Shortcut {
        sequences: [StandardKey.Save]
        context: Qt.ApplicationShortcut
        onActivated: win.apply()
    }
    Connections {
        target: win.backend
        function onSaved(message, enabled) {
            win.saving = false;
            win.autoStart = enabled;
            win.notice = "";
            if (message) {
                win.saveError = message;
                body.contentY = 0;
                return;
            }
            win.config = win.pendingSave;
            win.dirty = false;
            win.notice = "Настройки сохранены";
            feedback.restart();
            if (!win.online)
                win.scan();
        }
        function onDisconnected() {
            debounce.stop();
            win.control = false;
            win.devices = win.backend.scan();
            win.deviceIndex = -1;
        }
        function onColors(value) {
            win.systemTheme = value;
        }
        function onState(connected, message) {
            if (connected && !win.online) {
                win.reading = {
                    points: [],
                    status: "Ожидание касания",
                    edge: "",
                    result: ""
                };
            }
            if (!connected && message)
                win.control = false;
            win.connecting = !connected && !message;
            win.online = connected;
            win.errorText = message;
            if (!connected) {
                win.trails = [];
                win.reading = {
                    points: [],
                    status: message ? "Устройство недоступно" : "Подключение…",
                    edge: "",
                    result: ""
                };
                trace.requestPaint();
            }
        }
        function onFrame(value) {
            if (!win.online)
                return;
            let previous = win.reading.points;
            win.reading = value;
            if (previous.length === value.points.length && value.points.every((p, i) => p.key === previous[i].key && p.x === previous[i].x && p.y === previous[i].y))
                return;
            if (!win.motion) {
                trace.requestPaint();
                return;
            }
            let now = Date.now();
            for (let point of value.points)
                win.trails.push({
                    t: now,
                    x: point.x,
                    y: point.y,
                    key: point.key
                });
            if (!trace.visible) {
                win.trails = [];
                return;
            }
            if (!fade.running) {
                trace.requestPaint();
                if (value.points.length)
                    fade.start();
            }
        }
    }
    component Txt: Label {
        color: win.ink
        font.pixelSize: 14
        verticalAlignment: Text.AlignVCenter
    }
    component Cmd: Button {
        id: btn
        property bool primary: false
        opacity: enabled ? 1 : 0.5
        implicitHeight: 38
        leftPadding: 15
        rightPadding: 15
        contentItem: Txt {
            text: btn.text
            horizontalAlignment: Text.AlignHCenter
            color: btn.primary ? win.color : win.ink
            font.weight: Font.Medium
        }
        background: Rectangle {
            radius: 8
            color: btn.primary ? (btn.hovered ? Qt.tint(win.accent, Qt.alpha(win.ink, 0.16)) : win.accent) : btn.hovered ? win.fieldColor : win.panel
            Behavior on color {
                enabled: win.motion
                ColorAnimation {
                    duration: 140
                }
            }
            border.color: btn.visualFocus ? win.ink : btn.primary ? win.accent : win.line
            border.width: btn.visualFocus ? 2 : 1
            opacity: btn.down ? 0.7 : 1
        }
    }
    component Choice: ComboBox {
        id: box
        implicitHeight: 41
        property string symbol: ""
        property var labels: []
        displayText: labels[currentIndex] ?? currentText
        leftPadding: symbol ? 41 : 12
        rightPadding: 32
        contentItem: Txt {
            id: choiceText
            text: box.displayText
            elide: Text.ElideRight
        }
        Glyph {
            visible: !!box.symbol
            symbol: box.symbol
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            tint: box.symbol === "pad" ? win.dim : win.selectedColor
        }
        indicator: Glyph {
            symbol: "chevron"
            x: box.width - 29
            anchors.verticalCenter: parent.verticalCenter
            tint: win.dim
        }
        ToolTip.visible: hovered && choiceText.truncated
        ToolTip.text: displayText
        background: Rectangle {
            color: win.panel
            radius: 8
            border.color: box.visualFocus ? win.accent : box.hovered ? win.dim : win.line
        }
        delegate: ItemDelegate {
            id: option
            required property int index
            width: box.width - 8
            contentItem: Txt {
                text: box.labels[option.index] ?? box.textAt(option.index)
                elide: Text.ElideRight
            }
            background: Rectangle {
                color: box.highlightedIndex === option.index ? win.line : win.panel
            }
        }
        popup: Popup {
            y: box.height + 4
            width: box.width
            padding: 4
            implicitHeight: Math.min(300, contentItem.implicitHeight + 8)
            background: Rectangle {
                color: win.panel
                border.color: win.line
                radius: 8
            }
            contentItem: ListView {
                clip: true
                implicitHeight: contentHeight
                model: box.delegateModel
                currentIndex: box.highlightedIndex
            }
        }
    }
    component Assignment: ColumnLayout {
        id: assignment
        required property string caption
        required property string field
        property var options: ["same"].concat(win.actions)
        Layout.fillWidth: true
        Txt { text: assignment.caption }
        Choice {
            Layout.fillWidth: true
            Accessible.name: assignment.caption
            model: assignment.options
            labels: assignment.options.map(a => a === "same" ? win.tr("Как основное действие") : win.titles[win.actions.indexOf(a)])
            currentIndex: assignment.options.indexOf(win.zone[assignment.field])
            onActivated: i => win.edit(assignment.field, assignment.options[i])
        }
    }
    component Tune: ColumnLayout {
        id: tune
        required property string caption
        required property string field
        property string suffix: "%"
        property int low: 1
        required property int high
        property int increment: 1
        Layout.fillWidth: true
        spacing: 2
        RowLayout {
            Layout.fillWidth: true
            Txt {
                text: tune.caption
                Layout.fillWidth: true
            }
            Txt {
                text: win.zone[tune.field] + tune.suffix
                color: win.ink
                font.family: "Adwaita Mono"
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }
        }
        Slider {
            id: slider
            Layout.fillWidth: true
            Accessible.name: tune.caption
            implicitHeight: 22
            from: tune.low
            to: tune.high
            stepSize: tune.increment
            snapMode: Slider.SnapAlways
            value: win.zone[tune.field]
            onMoved: win.edit(tune.field, Math.round(value))
            background: Rectangle {
                x: slider.leftPadding
                y: (slider.height - height) / 2
                width: slider.availableWidth
                height: 4
                radius: 2
                color: win.line
                Rectangle {
                    width: slider.visualPosition * parent.width
                    height: 4
                    radius: 2
                    color: win.selectedColor
                }
            }
            handle: Rectangle {
                x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
                y: (slider.height - height) / 2
                width: 15
                height: 15
                radius: 8
                color: win.selectedColor
                border.width: slider.visualFocus ? 3 : 1
                border.color: slider.visualFocus ? win.ink : win.selectedColor
            }
        }
    }
    component Toggle: CheckBox {
        id: toggle
        implicitHeight: 30
        property bool endAligned: true
        Layout.fillWidth: endAligned
        padding: 0
        spacing: 10
        indicator: Rectangle {
            x: toggle.endAligned ? toggle.width - width : 0
            implicitWidth: 34
            implicitHeight: 18
            radius: 9
            y: (toggle.height - height) / 2
            color: toggle.checked ? win.accent : "#717171"
            border.color: toggle.visualFocus ? win.ink : "transparent"
            Rectangle {
                width: 12
                height: 12
                radius: 6
                x: toggle.checked ? 19 : 3
                Behavior on x {
                    enabled: win.motion
                    NumberAnimation {
                        duration: 140
                    }
                }
                y: 3
                color: toggle.checked ? win.color : win.ink
            }
        }
        contentItem: Txt {
            text: toggle.text
            font.pixelSize: 13
            rightPadding: toggle.endAligned ? 42 : 0
            elide: Text.ElideRight
            leftPadding: toggle.endAligned ? 0 : 44
        }
    }

    component Glyph: Item {
        id: glyph
        property string symbol
        property color tint: win.ink
        implicitWidth: 20
        implicitHeight: 20
        readonly property var paths: ({
                pad: "M4 5h16q2 0 2 2v10q0 2-2 2H4q-2 0-2-2V7q0-2 2-2z M16 5v14",
                sliders: "M3 5h18M3 12h18M3 19h18 M8 2v6M16 9v6M10 16v6",
                gear: "M9 3h6l1 3 3 1 2 5-2 5-3 1-1 3H9l-1-3-3-1-2-5 2-5 3-1z M15 12a3 3 0 1 1-6 0 3 3 0 1 1 6 0",
                chevron: "M6 9l6 6 6-6",
                refresh: "M20 7v5h-5 M20 12a8 8 0 1 0-2.3 5.7",
                volume: "M3 9v6h4l5 4V5L7 9H3z M15 9a4.2 4.2 0 0 1 0 6 M18 6a8.5 8.5 0 0 1 0 12",
                sun: "M16 12a4 4 0 1 1-8 0 4 4 0 1 1 8 0z M12 2.5v2 M12 19.5v2 M2.5 12h2 M19.5 12h2 M5.3 5.3l1.4 1.4 M17.3 17.3l1.4 1.4 M5.3 18.7l1.4-1.4 M17.3 6.7l1.4-1.4",
                tracks: "M5 6v12l10-6z M18.5 6v12",
                pause: "M4 6v12l9-6z M16.5 6v12 M20.5 6v12",
                off: "M20.5 12a8.5 8.5 0 1 1-17 0 8.5 8.5 0 1 1 17 0z M6 6l12 12",
                pulse: "M2 12h5l3-7 4 14 3-7h5",
                play: "M6 4.5v15L19 12z",
                theme: "M20.5 12a8.5 8.5 0 1 1-17 0 8.5 8.5 0 1 1 17 0z M12 3.5v17 M12 19l6-6 M12 14l6.3-6.3 M12 9l3.8-3.8"
            })
        Image {
            anchors.fill: parent
            fillMode: Image.PreserveAspectFit
            smooth: true
            // Supersample the strokes for small icons on the software renderer.
            sourceSize.width: Math.max(1, Math.ceil(width * 2))
            sourceSize.height: Math.max(1, Math.ceil(height * 2))
            source: {
                let path = glyph.paths[glyph.symbol];
                if (!path)
                    return "";
                let svg = '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">' + '<path fill="none" stroke="' + glyph.tint + '" stroke-width="1.7"' + ' stroke-linecap="round" stroke-linejoin="round" d="' + path + '"/></svg>';
                return "data:image/svg+xml," + encodeURIComponent(svg);
            }
        }
    }
    onActiveFocusItemChanged: {
        let item = activeFocusItem;
        if (!item || !item.activeFocus || !scroll || !scroll.contentItem)
            return;
        let node = item;
        while (node && node !== settingsColumn)
            node = node.parent;
        if (!node) {
            while (item && item !== stack) {
                if (item.parent === stack) {
                    let position = activeFocusItem.mapToItem(stack, 0, 0).y;
                    if (position < body.contentY)
                        body.contentY = Math.max(0, position - 8);
                    else if (position + activeFocusItem.height > body.contentY + body.height)
                        body.contentY = Math.min(body.contentHeight - body.height, position + activeFocusItem.height - body.height + 8);
                    break;
                }
                item = item.parent;
            }
            return;
        }
        let y = item.mapToItem(settingsColumn, 0, 0).y;
        let area = scroll.contentItem as Flickable;
        if (!area)
            return;
        if (y < area.contentY)
            area.contentY = Math.max(0, y - 12);
        if (y + item.height > area.contentY + scroll.height)
            area.contentY = Math.max(0, Math.min(area.contentHeight - scroll.height, y + item.height - scroll.height + 12));
    }
    component Divider: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: win.line
    }
    component Heading: Txt {
        font.pixelSize: 17
        font.weight: Font.DemiBold
    }
    component Panel: Rectangle {
        color: win.panel
        radius: 14
        border.color: win.line
        Layout.fillWidth: true
    }
    component Hint: Txt {
        color: win.dim
        font.pixelSize: 13
        elide: Text.ElideRight
        ToolTip.visible: truncated && hover.hovered
        ToolTip.text: text
        HoverHandler {
            id: hover
        }
    }
    component Dot: Rectangle {
        implicitWidth: 8
        implicitHeight: 8
        radius: 4
        color: win.online ? win.success : win.dim
    }
    component Metric: ColumnLayout {
        id: metric
        required property string caption
        required property string value
        Layout.fillWidth: true
        Layout.preferredWidth: 110
        Layout.minimumWidth: 100
        spacing: 4
        Hint {
            text: metric.caption
            font.pixelSize: 12
        }
        Txt {
            text: metric.value
            font.family: "Adwaita Mono"
        }
    }
    Rectangle {
        id: rail
        width: win.narrow ? 66 : win.compact ? 174 : 224
        height: parent.height
        color: win.light ? "#fafafa" : "#141414"
        Rectangle {
            anchors.right: parent.right
            width: 1
            height: parent.height
            color: win.line
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: win.narrow ? 10 : 12
            spacing: 6
            RowLayout {
                Layout.topMargin: 12
                Layout.leftMargin: win.narrow ? 1 : 6
                Layout.bottomMargin: 30
                spacing: 8
                Image {
                    Layout.preferredWidth: 44
                    Layout.preferredHeight: 44
                    source: win.brandIcon
                    sourceSize.width: 132
                    sourceSize.height: 132
                    fillMode: Image.PreserveAspectFit
                    mipmap: true
                }
                Txt {
                    visible: !win.narrow
                    text: "PadRim"
                    font.pixelSize: 23
                    font.bold: true
                }
            }
            Repeater {
                model: 4
                delegate: AbstractButton {
                    id: nav
                    required property int index
                    Layout.fillWidth: true
                    implicitHeight: 42
                    text: win.pages[index]
                    onClicked: win.page = index
                    ToolTip.visible: win.narrow && (hovered || visualFocus)
                    ToolTip.text: text
                    background: Rectangle {
                        radius: 8
                        color: win.page === nav.index ? (win.light ? "#e5e5e5" : "#292929") : nav.hovered ? win.fieldColor : "transparent"
                        border.color: nav.visualFocus ? win.ink : "transparent"
                        Behavior on color {
                            enabled: win.motion
                            ColorAnimation {
                                duration: 140
                            }
                        }
                        Rectangle {
                            visible: win.page === nav.index
                            width: 3
                            height: 22
                            radius: 2
                            color: win.accent
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                    contentItem: RowLayout {
                        spacing: 12
                        Glyph {
                            Layout.leftMargin: 12
                            symbol: ["pad", "sliders", "pulse", "gear"][nav.index]
                            tint: label.color
                        }
                        Txt {
                            id: label
                            Layout.fillWidth: true
                            visible: !win.narrow
                            text: nav.text
                            color: win.page === nav.index ? win.ink : win.dim
                            font.bold: win.page === nav.index
                        }
                    }
                }
            }
            Item {
                Layout.fillHeight: true
            }
            Divider {}
            RowLayout {
                Layout.topMargin: 12
                Layout.leftMargin: win.narrow ? 18 : 8
                Dot {}
                Txt {
                    visible: !win.narrow
                    text: win.connection
                    font.pixelSize: 13
                }
            }
            Hint {
                visible: !win.narrow
                Layout.leftMargin: 8
                Layout.fillWidth: true
                Layout.bottomMargin: 16
                text: win.device?.path || "—"
                font.pixelSize: 11
            }
        }
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: win.gutter
        anchors.leftMargin: rail.width + win.gutter
        enabled: !win.saving
        spacing: win.compact ? 12 : 18
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            ColumnLayout {
                spacing: 3
                Txt {
                    text: win.page === 0 ? win.tr("Ваш тачпад") : win.pages[win.page]
                    font.pixelSize: win.compact ? 25 : 28
                    font.bold: true
                }
                Hint {
                    visible: win.page === 0 && !win.narrow
                    text: win.tr("Настройте жесты по краям тачпада.")
                }
            }
            Item {
                Layout.fillWidth: true
                Layout.preferredWidth: 1000
            }
            Choice {
                id: deviceChoice
                Layout.alignment: Qt.AlignRight
                Layout.preferredWidth: win.compact ? 205 : 260
                symbol: "pad"
                Layout.minimumWidth: 130
                model: win.devices
                textRole: "name"
                currentIndex: win.devices.length ? win.deviceIndex : -1
                Accessible.name: win.tr("Тачпад")
                displayText: win.deviceIndex < 0 ? (win.devices.length ? win.tr("Выберите тачпад") : win.tr("Нет тачпада")) : win.device?.name || ""
                enabled: win.devices.length > 0
                onActivated: i => {
                    win.deviceIndex = i;
                    win.control = false;
                    win.dirty = true;
                    win.restart();
                }
            }

            Cmd {
                implicitWidth: 42
                Accessible.name: win.tr("Обновить список устройств")
                ToolTip.text: Accessible.name
                ToolTip.visible: hovered || visualFocus
                onClicked: win.scan()
                Glyph {
                    anchors.centerIn: parent
                    symbol: "refresh"
                }
            }
        }
        Flickable {
            id: body
            Layout.fillHeight: true
            Layout.fillWidth: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: stack.height
            ScrollBar.vertical: ScrollBar {}
            NumberAnimation {
                id: reveal
                target: stack
                property: "opacity"
                from: 0.65
                to: 1
                duration: 190
            }
            ColumnLayout {
                id: stack
                width: body.width
                height: Math.max(body.height, implicitHeight)
                spacing: win.compact ? 12 : 18
                Panel {
                    visible: !!win.errorText || !!win.saveError
                    implicitHeight: errorLabel.implicitHeight + 22
                    TextEdit {
                        id: errorLabel
                        anchors.verticalCenter: parent.verticalCenter
                        x: win.inset
                        width: parent.width - 2 * x
                        color: win.danger
                        readOnly: true
                        selectByMouse: true
                        wrapMode: TextEdit.Wrap
                        text: win.tr(win.saveError || win.errorText)
                    }
                }
                Panel {
                    visible: win.page !== 3
                    implicitHeight: win.compact ? 48 : 60
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: win.inset
                        anchors.rightMargin: win.inset
                        spacing: 10
                        Dot {}
                        Txt {
                            text: win.online ? (win.control ? win.tr("Управление включено") : win.tr("Режим диагностики")) : win.connection
                            font.weight: Font.DemiBold
                        }
                        Hint {
                            Layout.fillWidth: true
                            text: !win.online ? "" : win.control ? win.tr("Жесты управляют системой.") : win.tr("Жесты распознаются без выполнения действий.")
                        }
                        Toggle {
                            Layout.fillWidth: false
                            Layout.preferredWidth: 36
                            enabled: win.online
                            opacity: enabled ? 1 : 0.4
                            Accessible.name: win.tr("Управление")
                            checked: win.control
                            onClicked: {
                                win.control = checked;
                                win.restart();
                            }
                        }
                    }
                }
                GridLayout {
                    visible: win.page <= 1
                    columns: win.narrow ? 1 : 2
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    rowSpacing: 12
                    columnSpacing: win.compact ? 12 : 18
                    Panel {
                        Layout.minimumHeight: win.narrow ? 360 : win.compact ? 348 : 430
                        Layout.fillHeight: true
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: win.inset
                            spacing: 10
                            RowLayout {
                                Heading {
                                    Layout.fillWidth: true
                                    text: win.tr("Карта жестов")
                                }
                                Dot {}
                                Hint {
                                    text: win.connection
                                }
                            }
                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Rectangle {
                                    id: pad
                                    readonly property real ratio: win.reading.ratio || 1.69
                                    width: Math.max(0, Math.min(parent.width - 12, (parent.height - 6) * ratio))
                                    height: width / ratio
                                    anchors.centerIn: parent
                                    radius: 18
                                    color: win.fieldColor
                                    border.color: win.line
                                    Canvas {
                                        id: dots
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        onWidthChanged: requestPaint()
                                        onHeightChanged: requestPaint()
                                        onPaint: {
                                            let ctx = getContext("2d");
                                            ctx.reset();
                                            ctx.fillStyle = Qt.alpha(win.ink, 0.15);
                                            for (let x = width / 2 % 18; x < width; x += 18)
                                                for (let y = height / 2 % 18; y < height; y += 18)
                                                    ctx.fillRect(x, y, 1.5, 1.5);
                                        }
                                        Connections {
                                            target: win
                                            function onInkChanged() {
                                                dots.requestPaint();
                                            }
                                        }
                                    }
                                    Item {
                                        anchors.centerIn: parent
                                        width: 16
                                        height: 16
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: 15
                                            height: 1
                                            color: win.line
                                        }
                                        Rectangle {
                                            anchors.centerIn: parent
                                            height: 15
                                            width: 1
                                            color: win.line
                                        }
                                    }
                                    Repeater {
                                        model: 4
                                        delegate: Rectangle {
                                            id: strip
                                            required property int index
                                            property bool vertical: index < 2
                                            property var settings: win.config.zones[win.sides[index]]
                                            property bool selected: win.page === 1 && win.side === index
                                            property bool active: win.reading.points.length > 0 && win.reading.edge === win.sides[index]
                                            property int actionIndex: win.actions.indexOf(settings.action)
                                            property color hue: actionIndex === 0 && !selected ? win.dim : win.hues[index]
                                            width: vertical ? (pad.width - 12) * settings.width / 100 : pad.width - 12
                                            height: vertical ? pad.height - 12 - topSize - bottomSize : (pad.height - 12) * settings.width / 100
                                            x: index === 0 ? pad.width - width - 6 : 6
                                            property real topSize: (pad.height - 12) * win.config.zones.top.width / 100
                                            property real bottomSize: (pad.height - 12) * win.config.zones.bottom.width / 100
                                            y: vertical ? 6 + topSize : index === 2 ? pad.height - height - 6 : 6
                                            radius: Math.min(14, width / 2, height / 2)
                                            color: Qt.alpha(hue, active ? 0.35 : selected ? 0.26 : win.hoverSide === index ? 0.23 : actionIndex === 0 ? 0.06 : 0.14)
                                            border.color: Qt.alpha(hue, selected || active ? 0.95 : win.hoverSide === index ? 0.8 : 0.55)
                                            border.width: selected ? 2 : 1
                                            Behavior on color {
                                                enabled: win.motion
                                                ColorAnimation {
                                                    duration: 160
                                                }
                                            }
                                            visible: !(selected && settings.segments && settings.segments.length)
                                            z: selected ? 2 : 1
                                            Glyph {
                                                anchors.centerIn: parent
                                                symbol: win.icons[strip.actionIndex]
                                                tint: strip.hue
                                                width: Math.min(20, (strip.vertical ? strip.width : strip.height) * 0.83)
                                                height: width
                                            }
                                            MouseArea {
                                                id: hit
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onEntered: win.hoverSide = strip.index
                                                onExited: win.hoverSide = -1
                                                onClicked: win.openZone(strip.index)
                                                ToolTip.visible: containsMouse
                                                ToolTip.delay: 300
                                                ToolTip.text: win.names[strip.index] + " · " + win.titles[strip.actionIndex]
                                            }
                                        }
                                    }
                                    Item {
                                        id: zoneEditor
                                        anchors.fill: parent
                                        visible: win.page === 1
                                        z: 4
                                        property bool vertical: win.side < 2
                                        function coordinate(area, x, y) {
                                            let point = area.mapToItem(zoneEditor, x, y);
                                            return 100 * (vertical ? point.y / height : point.x / width);
                                        }
                                        Repeater {
                                            model: (win.edgeSettings.segments || []).length
                                            delegate: Rectangle {
                                                id: segmentRect
                                                objectName: "segment" + index
                                                required property int index
                                                property var modelData: win.edgeSettings.segments[index]
                                                property bool selected: win.segmentIndex === index
                                                x: zoneEditor.vertical ? (win.side === 0 ? pad.width * (1-win.edgeSettings.width/100) : 0) : pad.width * modelData.start / 100
                                                y: zoneEditor.vertical ? pad.height * modelData.start / 100 : (win.side === 2 ? pad.height * (1-win.edgeSettings.width/100) : 0)
                                                width: pad.width * (zoneEditor.vertical ? win.edgeSettings.width : modelData.end-modelData.start) / 100
                                                height: pad.height * (zoneEditor.vertical ? modelData.end-modelData.start : win.edgeSettings.width) / 100
                                                radius: 5
                                                color: Qt.alpha(win.selectedColor, selected ? 0.28 : 0.10)
                                                border.color: selected ? win.selectedColor : Qt.alpha(win.selectedColor, 0.55)
                                                border.width: selected ? 2 : 1
                                                Txt {
                                                    anchors.centerIn: parent
                                                    text: segmentRect.index + 1
                                                    font.pixelSize: 12
                                                    font.weight: Font.DemiBold
                                                    color: win.selectedColor
                                                }
                                                MouseArea {
                                                    objectName: "segmentDrag" + segmentRect.index
                                                    anchors.fill: parent
                                                    preventStealing: true
                                                    cursorShape: Qt.SizeAllCursor
                                                    property real initial
                                                    property var origin
                                                    onPressed: mouse => {
                                                        win.segmentIndex = segmentRect.index;
                                                        initial = zoneEditor.coordinate(this, mouse.x, mouse.y);
                                                        origin = {start: segmentRect.modelData.start, end: segmentRect.modelData.end};
                                                    }
                                                    onPositionChanged: mouse => {
                                                        if (pressed) win.moveSegment(segmentRect.index, "move",
                                                            zoneEditor.coordinate(this, mouse.x, mouse.y)-initial, origin);
                                                    }
                                                }
                                                Repeater {
                                                    model: ["start", "end"]
                                                    delegate: Rectangle {
                                                        id: boundary
                                                        required property string modelData
                                                        width: zoneEditor.vertical ? segmentRect.width : 10
                                                        height: zoneEditor.vertical ? 10 : segmentRect.height
                                                        x: zoneEditor.vertical ? 0 : (modelData === "start" ? 0 : segmentRect.width-width)
                                                        y: zoneEditor.vertical ? (modelData === "start" ? 0 : segmentRect.height-height) : 0
                                                        radius: 3
                                                        color: "transparent"
                                                        Rectangle {
                                                            anchors.centerIn: parent
                                                            width: zoneEditor.vertical ? Math.min(16, parent.width-4) : 3
                                                            height: zoneEditor.vertical ? 3 : Math.min(16, parent.height-4)
                                                            radius: 1.5
                                                            color: win.selectedColor
                                                        }
                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: zoneEditor.vertical ? Qt.SizeVerCursor : Qt.SizeHorCursor
                                                            onPressed: win.segmentIndex = segmentRect.index
                                                            onPositionChanged: mouse => {
                                                                if (pressed) win.moveSegment(segmentRect.index, boundary.modelData,
                                                                    zoneEditor.coordinate(this, mouse.x, mouse.y), {});
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        Rectangle {
                                            width: zoneEditor.vertical ? 10 : parent.width
                                            height: zoneEditor.vertical ? parent.height : 10
                                            x: win.side === 0 ? parent.width*(1-win.edgeSettings.width/100)-5 : win.side === 1 ? parent.width*win.edgeSettings.width/100-5 : 0
                                            y: win.side === 2 ? parent.height*(1-win.edgeSettings.width/100)-5 : win.side === 3 ? parent.height*win.edgeSettings.width/100-5 : 0
                                            color: "transparent"
                                            Rectangle {
                                                anchors.centerIn: parent
                                                width: zoneEditor.vertical ? 3 : 32
                                                height: zoneEditor.vertical ? 32 : 3
                                                radius: 1.5
                                                color: win.selectedColor
                                            }
                                            radius: 4
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: zoneEditor.vertical ? Qt.SizeHorCursor : Qt.SizeVerCursor
                                                onPositionChanged: mouse => {
                                                    if (!pressed) return;
                                                    let point = mapToItem(zoneEditor, mouse.x, mouse.y);
                                                    let value = zoneEditor.vertical ? point.x/zoneEditor.width : point.y/zoneEditor.height;
                                                    if (win.side === 0 || win.side === 2) value = 1-value;
                                                    win.edit("width", Math.max(2, Math.min(35, Math.round(value*100))));
                                                }
                                            }
                                        }
                                    }
                                    Canvas {
                                        id: trace
                                        onVisibleChanged: if (visible)
                                            requestPaint()
                                        anchors.fill: parent
                                        z: 3
                                        Connections {
                                            target: win
                                            function onInkChanged() {
                                                trace.requestPaint();
                                            }
                                        }
                                        onPaint: {
                                            let ctx = getContext("2d"), now = Date.now(), last = {};
                                            ctx.reset();
                                            for (let p of win.trails) {
                                                let prev = last[p.key];
                                                if (prev) {
                                                    ctx.strokeStyle = Qt.alpha(win.ink, Math.max(0, 1 - (now - p.t) / 800));
                                                    ctx.lineWidth = 3;
                                                    ctx.lineCap = "round";
                                                    ctx.beginPath();
                                                    ctx.moveTo(prev.x * width / 100, prev.y * height / 100);
                                                    ctx.lineTo(p.x * width / 100, p.y * height / 100);
                                                    ctx.stroke();
                                                }
                                                last[p.key] = p;
                                            }
                                            for (let p of win.reading.points) {
                                                let x = p.x * width / 100, y = p.y * height / 100;
                                                ctx.fillStyle = win.ink;
                                                ctx.beginPath();
                                                ctx.arc(x, y, 5, 0, 2 * Math.PI);
                                                ctx.fill();
                                                ctx.fillStyle = Qt.alpha(win.ink, 0.18);
                                                ctx.lineWidth = 1.5;
                                                ctx.beginPath();
                                                ctx.arc(x, y, 13, 0, 2 * Math.PI);
                                                ctx.fill();
                                            }
                                        }
                                        Timer {
                                            id: fade
                                            interval: 17
                                            repeat: true
                                            onTriggered: {
                                                let cutoff = Date.now() - 800;
                                                while (win.trails.length && win.trails[0].t < cutoff)
                                                    win.trails.shift();
                                                trace.requestPaint();
                                                if (!win.trails.length)
                                                    fade.stop();
                                            }
                                        }
                                    }
                                }
                            }
                            Hint {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: win.page === 1 && win.segmentIndex >= 0 ? win.tr("Зона") + " " + (win.segmentIndex+1) + " · " + win.titles[win.actions.indexOf(win.zone.action)] : win.reading.result ? win.tr(win.reading.result) : win.hoverSide >= 0 ? win.names[win.hoverSide] + " · " + win.titles[win.actions.indexOf(win.config.zones[win.sides[win.hoverSide]].action)] : win.tr("Выберите край для настройки жеста.")
                                color: win.reading.result ? win.ink : win.dim
                            }
                        }
                    }
                    Panel {
                        visible: win.page === 0
                        Layout.preferredWidth: win.compact ? 280 : 310
                        Layout.maximumWidth: win.narrow ? Infinity : Layout.preferredWidth
                        Layout.minimumHeight: win.compact ? 348 : 430
                        Layout.fillHeight: true
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: win.inset
                            spacing: win.compact ? 8 : 12
                            Heading {
                                text: win.tr("Действия по краям")
                                Layout.bottomMargin: 4
                            }
                            Repeater {
                                model: 4
                                delegate: AbstractButton {
                                    id: card
                                    required property int index
                                    readonly property int edge: win.order[index]
                                    readonly property int actionIndex: win.actions.indexOf(win.config.zones[win.sides[edge]].action)
                                    readonly property color hue: actionIndex === 0 ? win.dim : win.hues[edge]
                                    readonly property bool active: win.reading.points.length > 0 && win.reading.edge === win.sides[edge]
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.minimumHeight: 58
                                    Layout.maximumHeight: 80
                                    text: win.names[edge] + " · " + win.titles[actionIndex]
                                    onClicked: win.openZone(edge)
                                    onHoveredChanged: win.hoverSide = hovered ? edge : -1
                                    background: Rectangle {
                                        color: card.hovered ? Qt.tint(win.fieldColor, Qt.alpha(card.hue, 0.06)) : win.fieldColor
                                        border.color: card.visualFocus ? win.ink : card.active || win.hoverSide === card.edge ? card.hue : win.line
                                        radius: 10
                                        Behavior on color {
                                            enabled: win.motion
                                            ColorAnimation {
                                                duration: 140
                                            }
                                        }
                                    }
                                    contentItem: RowLayout {
                                        spacing: 10
                                        Rectangle {
                                            Layout.leftMargin: 10
                                            implicitWidth: 36
                                            implicitHeight: 36
                                            radius: 9
                                            color: Qt.alpha(card.hue, 0.11)
                                            Glyph {
                                                anchors.centerIn: parent
                                                symbol: win.icons[card.actionIndex]
                                                tint: card.hue
                                            }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 3
                                            Txt {
                                                text: win.names[card.edge]
                                                font.weight: Font.DemiBold
                                            }
                                            Hint {
                                                Layout.fillWidth: true
                                                text: win.titles[card.actionIndex]
                                                color: card.hue
                                            }
                                        }
                                        Glyph {
                                            Layout.rightMargin: 8
                                            symbol: "chevron"
                                            rotation: -90
                                            tint: win.dim
                                        }
                                    }
                                }
                            }
                            Item {
                                Layout.fillHeight: true
                                Layout.preferredHeight: 0
                                Layout.maximumHeight: Math.max(0, parent.height - 400)
                            }
                        }
                    }
                    Panel {
                        id: editor
                        visible: win.page === 1
                        Layout.preferredWidth: 340
                        Layout.maximumWidth: win.narrow ? Infinity : 340
                        Layout.minimumHeight: win.narrow ? settingsColumn.implicitHeight + 36 : 348
                        Layout.fillHeight: true
                        ScrollView {
                            id: scroll
                            anchors.fill: parent
                            anchors.margins: win.inset
                            clip: true
                            contentWidth: availableWidth
                            ColumnLayout {
                                id: settingsColumn
                                width: scroll.availableWidth - 8
                                spacing: 12
                                Txt {
                                    text: win.tr("Настройка края")
                                    font.pixelSize: 16
                                    font.weight: Font.DemiBold
                                }
                                Choice {
                                    id: edgeChoice
                                    objectName: "edgeChoice"
                                    Layout.fillWidth: true
                                    Accessible.name: win.tr("Жесты")
                                    model: win.sides
                                    labels: win.names
                                    currentIndex: win.side
                                    onActivated: i => win.side = i
                                }
                                Hint {
                                    text: win.tr("Перетаскивайте зоны и их границы на схеме.")
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }
                                RowLayout {
                                    Cmd {
                                        Layout.fillWidth: true
                                        text: win.tr("Добавить зону")
                                        enabled: (win.edgeSettings.segments || []).length < 12 && (!win.edgeSettings.segments.length || win.edgeSettings.segments.some(item => item.end-item.start >= 10))
                                        onClicked: win.addSegment()
                                    }
                                    Cmd {
                                        text: win.tr("Удалить")
                                        enabled: win.segmentIndex >= 0
                                        onClicked: {
                                            let items = JSON.parse(JSON.stringify(win.edgeSettings.segments));
                                            items.splice(win.segmentIndex, 1);
                                            if (!items.length) {
                                                win.segmentIndex = -1;
                                                win.edit("action", "off");
                                                win.edit("secondAction", "same");
                                            }
                                            win.updateSegments(items, -1);
                                        }
                                    }
                                }
                                Choice {
                                    visible: (win.edgeSettings.segments || []).length > 0
                                    Layout.fillWidth: true
                                    objectName: "segmentChoice"
                                    Accessible.name: win.tr("Участок края")
                                    model: ["all"].concat((win.edgeSettings.segments || []).map((item, i) => i))
                                    labels: [win.tr("Весь край")].concat((win.edgeSettings.segments || []).map((item, i) =>
                                        win.tr("Зона") + " " + (i+1) + " · " + item.start + "–" + item.end + "%"))
                                    currentIndex: win.segmentIndex + 1
                                    onActivated: i => win.segmentIndex = i-1
                                }
                                Hint {
                                    visible: win.segmentIndex >= 0
                                    text: win.tr("Действия относятся к выбранной зоне.")
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                }
                                Divider {}
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 7
                                    Txt {
                                        text: win.tr("Действие")
                                        color: win.dim
                                        font.pixelSize: 13
                                    }
                                    Choice {
                                        enabled: !(win.edgeSettings.segments || []).length || win.segmentIndex >= 0
                                        id: actionChoice
                                        objectName: "actionChoice"
                                        Layout.fillWidth: true
                                        model: win.actions
                                        labels: win.titles
                                        currentIndex: win.actions.indexOf(win.zone.action)
                                        symbol: win.icons[currentIndex] || ""
                                        Accessible.name: win.tr("Действие")
                                        onActivated: i => win.edit("action", win.actions[i])
                                    }
                                }
                                Assignment {
                                    caption: win.side < 2 ? win.tr("Свайп вниз") : win.tr("Свайп влево")
                                    enabled: !(win.edgeSettings.segments || []).length || win.segmentIndex >= 0
                                    field: "reverseAction"
                                }
                                Assignment {
                                    caption: win.side < 2 ? win.tr("Нижняя половина") : win.tr("Правая половина")
                                    visible: !(win.edgeSettings.segments || []).length
                                    field: "secondAction"
                                }
                                Assignment {
                                    visible: !(win.edgeSettings.segments || []).length && win.zone.secondAction !== "same"
                                    caption: win.tr("Обратный свайп второй зоны")
                                    field: "secondReverse"
                                }
                                Toggle {
                                    text: win.tr("Два пальца на краю")
                                    checked: win.zone.twoFingers
                                    onClicked: win.edit("twoFingers", checked)
                                }
                                Tune {
                                    caption: win.tr("Удержание перед свайпом")
                                    field: "hold"; low: 0; high: 1000; increment: 50; suffix: win.tr(" мс")
                                }
                                Cmd {
                                    visible: win.side < 2 && !win.zone.twoFingers
                                    Layout.fillWidth: true
                                    text: win.tr("Угловые жесты") + (win.showCorners ? "  −" : "  +")
                                    onClicked: win.showCorners = !win.showCorners
                                }
                                ColumnLayout {
                                    visible: win.showCorners
                                    Layout.fillWidth: true
                                Repeater {
                                    model: win.side < 2 && !win.zone.twoFingers ? ["upperSwipe","upperHold","lowerSwipe","lowerHold"] : []
                                    Assignment {
                                        required property string modelData
                                        required property int index
                                        caption: [win.tr("Верхний угол · свайп"), win.tr("Верхний угол · удержание"), win.tr("Нижний угол · свайп"), win.tr("Нижний угол · удержание")][index]
                                        field: modelData
                                        options: ["off","pause","next","previous","mic"]
                                    }
                                }
                                }
                                Divider {}
                                Tune {
                                    caption: win.tr("Ширина зоны")
                                    field: "width"
                                    low: 2
                                    high: 35
                                }
                                Cmd {
                                    Layout.fillWidth: true
                                    text: win.tr("Распознавание") + (win.showRecognition ? "  −" : "  +")
                                    onClicked: win.showRecognition = !win.showRecognition
                                }
                                ColumnLayout {
                                    visible: win.showRecognition
                                    Layout.fillWidth: true
                                Tune {
                                    caption: win.tr("Порог движения")
                                    field: "threshold"
                                    high: 30
                                }
                                Tune {
                                    caption: win.tr("Время распознавания")
                                    field: "timeout"
                                    suffix: win.tr(" мс")
                                    low: 50
                                    high: 1000
                                    increment: 10
                                }
                                }
                                Divider {
                                    visible: win.analog || win.zone.action === "tracks"
                                }
                                Toggle {
                                    visible: win.analog
                                    text: win.tr("Пошаговый режим")
                                    checked: win.zone.stepped
                                    onClicked: win.edit("stepped", checked)
                                }
                                Toggle {
                                    visible: win.analog && !win.zone.stepped
                                    text: win.tr("Относительная регулировка")
                                    checked: win.zone.relative
                                    onClicked: win.edit("relative", checked)
                                }
                                Toggle {
                                    visible: win.analog && win.zone.relative && !win.zone.stepped
                                    text: win.tr("Ускорение по скорости свайпа")
                                    checked: win.zone.accelerate
                                    onClicked: win.edit("accelerate", checked)
                                }
                                Tune {
                                    visible: win.analog
                                    caption: win.tr("Минимум")
                                    field: "minimum"; low: 0; high: win.zone.maximum
                                }
                                Tune {
                                    visible: win.analog
                                    caption: win.tr("Максимум")
                                    field: "maximum"; low: win.zone.minimum; high: 100
                                }
                                Tune {
                                    visible: win.analog && win.zone.stepped
                                    caption: win.tr("Шаг")
                                    field: "step"
                                    high: 30
                                }
                                Toggle {
                                    visible: win.analog || win.zone.action === "tracks"
                                    text: win.tr("Инверсия направления")
                                    checked: win.zone.invert
                                    onClicked: win.edit("invert", checked)
                                }
                            }
                        }
                    }
                }
                Panel {
                    visible: win.page !== 3
                    implicitHeight: win.compact ? 62 : 76
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: win.inset
                        anchors.rightMargin: win.inset
                        spacing: 12
                        Glyph {
                            symbol: "pulse"
                            tint: win.dim
                        }
                        Hint {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 200
                            Layout.maximumWidth: parent.width * 0.34
                            color: win.ink
                            text: win.online ? win.tr(win.reading.status) : win.connection
                        }
                        Rectangle {
                            implicitWidth: 1
                            implicitHeight: 36
                            color: win.line
                        }
                        Metric {
                            caption: win.tr("Пальцев")
                            value: win.online ? win.reading.points.length : "—"
                        }
                        Rectangle {
                            implicitWidth: 1
                            implicitHeight: 36
                            color: win.line
                        }
                        Metric {
                            caption: win.tr("Координата X")
                            value: win.reading.points.length ? win.reading.points[0].x.toFixed(1) + "%" : "—"
                        }
                        Rectangle {
                            implicitWidth: 1
                            implicitHeight: 36
                            color: win.line
                        }
                        Metric {
                            caption: win.tr("Координата Y")
                            value: win.reading.points.length ? win.reading.points[0].y.toFixed(1) + "%" : "—"
                        }
                    }
                }
                Panel {
                    visible: win.page === 2
                    implicitHeight: details.implicitHeight + 2 * win.inset
                    ColumnLayout {
                        id: details
                        x: win.inset
                        y: x
                        width: parent.width - 2 * x
                        spacing: 12
                        Heading {
                            text: win.device?.name || win.connection
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                        }
                        Hint {
                            text: win.device?.path || "—"
                            Layout.fillWidth: true
                        }
                        Hint {
                            text: win.device?.identity || "—"
                            Layout.fillWidth: true
                        }
                        Divider {}
                        Txt {
                            text: win.names[win.sides.indexOf(win.reading.edge)] || "—"
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                        }
                        Txt {
                            text: win.tr(win.reading.result || "") || "—"
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                        }
                        Divider {}
                        Repeater {
                            model: win.page === 2 ? win.reading.points : []
                            delegate: RowLayout {
                                id: contact
                                required property var modelData
                                required property int index
                                Txt {
                                    Layout.fillWidth: true
                                    text: win.tr("Палец " + (contact.index + 1))
                                }
                                Metric {
                                    caption: win.tr("Координата X")
                                    value: contact.modelData.x.toFixed(1) + "% (" + contact.modelData.rawX + ")"
                                }
                                Metric {
                                    caption: win.tr("Координата Y")
                                    value: contact.modelData.y.toFixed(1) + "% (" + contact.modelData.rawY + ")"
                                }
                            }
                        }
                    }
                }
                Panel {
                    visible: win.page === 3
                    implicitHeight: preferences.implicitHeight + 2 * win.inset
                    Layout.maximumWidth: 720
                    ColumnLayout {
                        id: preferences
                        x: win.inset
                        y: x
                        width: parent.width - 2 * x
                        spacing: 16
                        RowLayout {
                            Txt {
                                Layout.fillWidth: true
                                text: win.tr("Язык")
                            }
                            Choice {
                                Layout.preferredWidth: 200
                                model: ["Русский", "English"]
                                Accessible.name: win.tr("Язык")
                                currentIndex: win.english ? 1 : 0
                                onActivated: i => {
                                    win.english = i === 1;
                                    if (!win.backend.saveLanguage(i ? "en" : "ru"))
                                        win.notice = "Не удалось сохранить язык";
                                }
                            }
                        }
                        RowLayout {
                            Txt {
                                Layout.fillWidth: true
                                text: win.tr("Тема оформления")
                            }
                            Choice {
                                Layout.preferredWidth: 200
                                property var themes: ["system", "light", "dark"]
                                model: themes
                                labels: [win.tr("Системная"), win.tr("Светлая"), win.tr("Тёмная")]
                                Accessible.name: win.tr("Тема оформления")
                                currentIndex: themes.indexOf(win.themePreference)
                                onActivated: i => {
                                    win.themePreference = themes[i];
                                    if (!win.backend.saveThemePreference(themes[i]))
                                        win.notice = "Не удалось сохранить тему";
                                }
                            }
                        }
                        Divider {
                        }
                        Toggle {
                            visible: win.backend.supportsLinuxOptions()
                            text: win.tr("Подавлять курсор")
                            endAligned: true
                            checked: win.config.exclusive
                            onClicked: {
                                win.config = Object.assign({}, win.config, {
                                    exclusive: checked
                                });
                                win.changedSettings();
                            }
                            ToolTip.visible: hovered
                            ToolTip.text: win.tr("Экспериментальная функция · только в режиме управления")
                        }
                        Toggle {
                            objectName: "autoStartToggle"
                            text: win.tr("Автозапуск")
                            endAligned: true
                            enabled: !win.saving
                            checked: win.autoStart
                            onClicked: {
                                win.autoStart = checked;
                                win.dirty = true;
                                win.notice = "";
                            }
                            ToolTip.visible: hovered || visualFocus
                            ToolTip.text: win.tr("Включает жесты при входе в систему.")
                        }
                        Toggle {
                            objectName: "backgroundToggle"
                            text: win.tr("Работать в фоне")
                            endAligned: true
                            enabled: !win.saving
                            checked: win.runInBackground
                            onClicked: {
                                win.runInBackground = checked;
                                win.dirty = true;
                                win.notice = "";
                            }
                            ToolTip.visible: hovered || visualFocus
                            ToolTip.text: win.tr("Жесты продолжают работать после закрытия окна.")
                        }

                        Hint {
                            visible: win.backend.supportsLinuxOptions() && (win.autoStart || win.runInBackground)
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            elide: Text.ElideNone
                            text: win.tr("Для доступа к тачпаду в фоне может потребоваться подтверждение администратора.")
                        }
                    }
                }
                Item {
                    visible: win.page >= 2
                    Layout.fillHeight: true
                }
            }
        }
        RowLayout {
            spacing: 10
            Hint {
                Layout.fillWidth: true
                text: win.tr(win.notice || (win.dirty ? "Есть изменения" : ""))
                color: win.dirty ? win.ink : win.dim
            }
            Cmd {
                objectName: "resetButton"
                text: win.tr("Сбросить")
                onClicked: {
                    win.config = win.backend.initial();
                    win.changedSettings();
                }
            }
            Cmd {
                visible: win.page <= 1 && !win.narrow
                text: win.page === 0 ? win.tr("Настроить жесты") : win.tr("Готово")
                onClicked: win.page = 1 - win.page
            }
            Cmd {
                text: win.tr("Применить")
                primary: true
                onClicked: win.apply()
            }
        }
    }
}
