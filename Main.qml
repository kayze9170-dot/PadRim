import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
    id: win
    required property var backend
    width: 1080
    height: 724
    minimumWidth: 820
    minimumHeight: 590
    title: "PadRim"
    visible: true
    property var systemTheme: ({})
    property string themePreference: "system"
    property bool english: false

    function tr(text) {
        return english ? backend.englishText(text) : text;
    }
    readonly property bool light: (themePreference === "system" ? systemTheme.mode : themePreference) === "light"
    color: (themePreference === "system" && systemTheme.background) || (light ? "#f5f3fa" : "#161a22")
    readonly property color ink: (themePreference === "system" && systemTheme.foreground) || (light ? "#222130" : "#edf0f6")
    readonly property color dim: Qt.tint(color, Qt.alpha(ink, 0.73))
    readonly property color line: Qt.tint(color, Qt.alpha(ink, 0.14))
    readonly property color panel: Qt.tint(color, Qt.alpha(ink, 0.046))
    readonly property var hues: light ? ["#00665b", "#985000", "#3557ad", "#7543aa"] : ["#69debd", "#f3bd73", "#88b4ff", "#c9a7ff"]
    readonly property var sides: ["right", "left", "bottom", "top"]
    readonly property var names: [win.tr("Правый край"), win.tr("Левый край"), win.tr("Нижний край"), win.tr("Верхний край")]
    readonly property var actions: ["off", "volume", "brightness", "tracks", "pause"]
    readonly property var titles: [win.tr("Отключено"), win.tr("Громкость"), win.tr("Яркость"), win.tr("Переключение треков"), win.tr("Пуск / пауза")]
    property var devices: []
    property int deviceIndex: -1
    property var config: backend.initial()
    property int side: 0
    property var zone: config.zones[sides[side]]
    readonly property color accent: light ? "#51459d" : "#c5b8ff"
    readonly property color selectedColor: hues[side]
    readonly property color fieldColor: Qt.tint(color, Qt.alpha(ink, 0.09))
    readonly property bool compact: width < 980 || height < 680
    readonly property int gutter: compact ? 16 : 24
    readonly property int inset: compact ? 14 : 20
    readonly property var icons: ["off", "volume", "sun", "tracks", "pause"]
    property bool connecting: true
    font.family: Qt.platform.os === "windows" ? "Segoe UI" : "Adwaita Sans"
    property bool analog: zone.action === "volume" || zone.action === "brightness"
    property bool control: false
    property bool online: false
    property bool dirty: false
    property bool autoStart: false
    property bool saving: false
    property var pendingSave
    onClosing: event => { event.accepted = !saving; }
    property string errorText: ""
    property string notice: ""
    property var reading: ({
            points: [],
            status: "Ожидание касания",
            edge: "",
            result: ""
        })
    property var trails: []
    property Item editorTrigger

    function openZone(index, trigger) {
        side = index;
        editorTrigger = trigger;
        zoneEditor.open();
    }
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
    function edit(key, value) {
        let copy = JSON.parse(JSON.stringify(config));
        copy.zones[sides[side]][key] = value;
        config = copy;
        changedSettings();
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
        zoneEditor.close();
        pendingSave = Object.assign({}, config, {
            path: devices[deviceIndex]?.path || config.path || "",
            identity: devices[deviceIndex]?.identity || config.identity || ""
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
        notice = config.warning || "";
        scan(true);
    }
    Timer {
        id: feedback
        interval: 2500
        onTriggered: notice = ""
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
                win.errorText = message;
                return;
            }
            win.config = win.pendingSave;
            win.dirty = false;
            win.notice = enabled ? "После закрытия — в фоне" : "Настройки сохранены";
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
            if (previous.length === value.points.length && value.points.every((p,i) =>
                p.key === previous[i].key && p.x === previous[i].x && p.y === previous[i].y))
                return;
            let now = Date.now();
            for (let point of value.points)
                win.trails.push({
                    t: now,
                    x: point.x,
                    y: point.y,
                    key: point.key
                });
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
            color: btn.primary ? (btn.hovered ? Qt.tint(win.accent, Qt.alpha(win.ink, 0.16)) : win.accent)
                : btn.hovered ? win.fieldColor : win.panel
            border.color: btn.visualFocus ? win.ink : btn.primary ? win.accent : win.line
            border.width: btn.visualFocus ? 2 : 1
            opacity: btn.down ? 0.7 : 1
        }
    }
    component Choice: ComboBox {
        id: box
        implicitHeight: 41
        property string symbol: ""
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
            tint: win.selectedColor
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
            required property int index
            width: box.width - 8
            contentItem: Txt {
                text: box.textAt(index)
                elide: Text.ElideRight
            }
            background: Rectangle {
                color: box.highlightedIndex === index ? win.line : win.panel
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
    component Tune: ColumnLayout {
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
                text: caption
                Layout.fillWidth: true
            }
            Txt {
                text: win.zone[field] + suffix
                color: win.ink
                font.family: "Adwaita Mono"
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }
        }
        Slider {
            id: slider
            Layout.fillWidth: true
            Accessible.name: caption
            implicitHeight: 22
            from: low
            to: high
            stepSize: increment
            snapMode: Slider.SnapAlways
            value: win.zone[field]
            onMoved: win.edit(field, Math.round(value))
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
            color: toggle.checked ? win.accent : win.line
            border.color: toggle.visualFocus ? win.ink : "transparent"
            Rectangle {
                width: 12
                height: 12
                radius: 6
                x: toggle.checked ? 19 : 3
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
                let svg = '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">'
                    + '<path fill="none" stroke="' + glyph.tint + '" stroke-width="1.9"'
                    + ' stroke-linecap="round" stroke-linejoin="round" d="' + path + '"/></svg>';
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
        if (!node)
            return;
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
        font.pixelSize: 19
        font.weight: Font.DemiBold
    }
    component ThemeOption: MenuItem {
        required property string preference
        checkable: true
        autoExclusive: true
        checked: win.themePreference === preference
        onTriggered: {
            win.themePreference = preference;
            if (!win.backend.saveThemePreference(preference))
                win.notice = "Не удалось сохранить тему";
        }
    }
    component ZoneButton: AbstractButton {
        id: tab
        required property int index
        readonly property bool activeEdge: win.reading.edge === win.sides[index]
        readonly property int actionIndex: win.actions.indexOf(win.config.zones[win.sides[index]].action)
        readonly property color hue: actionIndex === 0 ? win.dim : win.hues[index]
        implicitHeight: win.compact ? 46 : 54
        text: win.names[index]
        Accessible.name: text + " · " + win.titles[actionIndex]
        onClicked: win.openZone(index, tab)
        background: Rectangle {
            radius: 12
            color: tab.activeEdge || tab.hovered ? Qt.tint(win.panel, Qt.alpha(tab.hue, 0.12)) : win.color
            border.color: tab.visualFocus ? win.ink : tab.activeEdge || tab.hovered ? tab.hue : win.line
            border.width: tab.visualFocus ? 2 : 1
        }
        contentItem: RowLayout {
            spacing: 10
            Rectangle {
                Layout.preferredWidth: win.compact ? 30 : 36
                Layout.preferredHeight: width
                radius: 8
                color: Qt.alpha(tab.hue, 0.11)
                Glyph {
                    anchors.centerIn: parent
                    tint: tab.hue
                    symbol: win.icons[tab.actionIndex]
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Txt {
                    Layout.fillWidth: true
                    text: tab.text
                    elide: Text.ElideRight
                    font.weight: Font.DemiBold
                }
                Txt {
                    id: assignment
                    Layout.fillWidth: true
                    text: win.titles[tab.actionIndex]
                    elide: Text.ElideRight
                    font.pixelSize: 12
                    color: tab.hue
                }
            }
        }
        leftPadding: win.compact ? 9 : 12
        rightPadding: leftPadding
        ToolTip.visible: hovered && assignment.truncated
        ToolTip.text: Accessible.name
    }

    ColumnLayout {
        anchors.fill: parent
        enabled: !win.saving
        spacing: 0
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: win.gutter
            Layout.rightMargin: win.gutter
            Layout.preferredHeight: win.compact ? 62 : 72
            spacing: win.compact ? 8 : 12
            Rectangle {
                width: 34
                height: 28
                radius: 8
                color: Qt.alpha(win.accent, 0.16)
                Rectangle {
                    x: 5
                    y: 5
                    width: 24
                    height: 18
                    radius: 4
                    color: "transparent"
                    border.color: win.accent
                    Rectangle {
                        x: 17
                        y: 3
                        width: 4
                        height: 12
                        radius: 2
                        color: win.accent
                    }
                }
            }
            Txt {
                text: "PadRim"
                font.pixelSize: 23
                font.weight: Font.Bold
                font.letterSpacing: -0.6
            }
            Rectangle {
                width: 1
                height: 24
                color: win.line
                Layout.leftMargin: 5
                Layout.rightMargin: 5
            }
            Choice {
                id: deviceChoice
                Layout.fillWidth: true
                Layout.maximumWidth: 350
                Layout.minimumWidth: 130
                model: win.devices
                textRole: "name"
                currentIndex: win.deviceIndex
                Accessible.name: win.tr("Тачпад")
                displayText: currentIndex < 0 ? (win.devices.length ? win.tr("Выберите тачпад") : win.tr("Нет тачпада")) : currentText
                enabled: win.devices.length > 0
                onActivated: i => {
                    win.deviceIndex = i;
                    win.control = false;
                    win.dirty = true;
                    win.restart();
                }
            }
            AbstractButton {
                id: refresh
                implicitWidth: win.errorText && !win.compact ? 107 : 36
                implicitHeight: 38
                Accessible.name: win.tr("Обновить список устройств")
                ToolTip.text: win.tr("Обновить")
                ToolTip.visible: hovered || visualFocus
                background: Rectangle {
                    radius: 8
                    color: refresh.hovered ? win.fieldColor : win.panel
                    border.color: refresh.visualFocus ? win.accent : win.line
                }
                Row {
                    anchors.centerIn: parent
                    spacing: 6
                    Glyph {
                        symbol: "refresh"
                        tint: win.dim
                    }
                    Txt {
                        text: win.tr("Обновить")
                        visible: !!win.errorText && !win.compact
                        height: 20
                    }
                }
                onClicked: win.scan()
            }
            Item {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
            }
            Rectangle {
                implicitWidth: modeRow.width + 8
                implicitHeight: 44
                color: win.panel
                radius: 11
                border.color: win.line
                Row {
                    id: modeRow
                    anchors.centerIn: parent
                    spacing: 3
                    Repeater {
                        model: 2
                        AbstractButton {
                            id: modeBtn
                            required property int index
                            property bool chosen: win.control === (index === 1)
                            text: index === 0 ? win.tr("Диагностика") : win.tr("Управление")
                            enabled: index === 0 || win.deviceIndex >= 0
                            opacity: enabled ? 1 : 0.5
                            Accessible.selected: chosen
                            implicitWidth: win.compact ? 128 : 144
                            implicitHeight: 36
                            background: Rectangle {
                                radius: 8
                                color: modeBtn.chosen ? Qt.alpha(win.accent, 0.15) : modeBtn.hovered ? win.fieldColor : "transparent"
                                border.color: modeBtn.visualFocus ? win.accent : "transparent"
                            }
                            Row {
                                anchors.centerIn: parent
                                spacing: 7
                                Glyph {
                                    symbol: modeBtn.index ? "play" : "pulse"
                                    tint: modeBtn.chosen ? win.accent : win.dim
                                }
                                Txt {
                                    text: modeBtn.text
                                    color: modeBtn.chosen ? win.accent : win.dim
                                    font.weight: Font.Medium
                                    height: 20
                                }
                            }
                            onClicked: {
                                win.control = index === 1;
                                debounce.stop();
                                win.restart();
                            }
                        }
                    }
                }
            }
            Cmd {
                text: win.english ? "RU" : "EN"
                Accessible.name: win.english ? "Switch to Russian" : "Переключить на английский"
                ToolTip.text: Accessible.name
                ToolTip.visible: hovered || visualFocus
                onClicked: {
                    win.english = !win.english;
                    if (!win.backend.saveLanguage(win.english ? "en" : "ru"))
                        win.notice = "Не удалось сохранить язык";
                }
            }
            AbstractButton {
                id: themeButton
                implicitWidth: 38
                implicitHeight: 38
                Accessible.name: win.tr("Тема оформления")
                ToolTip.text: Accessible.name
                ToolTip.visible: !themeMenu.visible && (hovered || visualFocus)
                background: Rectangle {
                    radius: 8
                    color: themeButton.hovered || themeMenu.visible ? win.fieldColor : win.panel
                    border.color: themeButton.visualFocus ? win.accent : win.line
                }
                Glyph {
                    anchors.centerIn: parent
                    symbol: "theme"
                    tint: win.ink
                }
                onClicked: themeMenu.open()
                Menu {
                    id: themeMenu
                    x: themeButton.width - width
                    y: themeButton.height + 6
                    width: 164
                    background: Rectangle {
                        radius: 8
                        color: win.panel
                        border.color: win.line
                    }
                    ThemeOption { text: win.tr("Системная"); preference: "system" }
                    ThemeOption { text: win.tr("Светлая"); preference: "light" }
                    ThemeOption { text: win.tr("Тёмная"); preference: "dark" }
                    onClosed: themeButton.forceActiveFocus(Qt.PopupFocusReason)
                }
            }
        }
        Divider {}
        Rectangle {
            visible: !!win.errorText
            Layout.fillWidth: true
            Layout.leftMargin: win.gutter
            Layout.rightMargin: win.gutter
            Layout.topMargin: 8
            implicitHeight: Math.min(56, errorMessage.implicitHeight + 12)
            radius: 9
            color: Qt.tint(win.panel, Qt.alpha(win.hues[1], 0.09))
            border.color: Qt.alpha(win.hues[1], 0.36)
            ScrollView {
                id: errorScroll
                anchors.fill: parent
                anchors.margins: 6
                leftPadding: 5
                rightPadding: 5
                clip: true
                contentWidth: availableWidth
                contentHeight: errorMessage.implicitHeight
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                TextEdit {
                    id: errorMessage
                    width: errorScroll.availableWidth
                    text: win.tr(win.errorText)
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    color: win.hues[1]
                    font.pixelSize: 13
                    Accessible.name: text
                }
            }
        }
        Rectangle {
            id: map
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: win.gutter
            Layout.rightMargin: win.gutter
            Layout.topMargin: 10
            radius: 19
            border.color: win.line
            color: win.panel
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.tint(win.panel, Qt.alpha(win.accent, 0.045)) }
                GradientStop { position: 1; color: win.panel }
            }

            function zoneButton(index) {
                return [east, west, south, north][index];
            }

            Heading {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: win.inset
                text: win.tr("Карта жестов")
            }
            Row {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: win.inset
                spacing: 7
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 7
                    height: 7
                    radius: 4
                    color: win.online ? win.hues[0] : win.connecting ? win.dim : win.hues[1]
                }
                Txt {
                    text: win.online ? win.tr("Подключён") : win.connecting ? win.tr("Подключение…") : win.tr("Нет связи")
                    font.pixelSize: 13
                    color: win.dim
                }
            }

            Rectangle {
                anchors.centerIn: pad
                width: pad.width + 16
                height: pad.height + 16
                radius: 26
                color: "transparent"
                border.color: win.line
            }
            Rectangle {
                anchors.left: west.right
                anchors.right: pad.left
                anchors.verticalCenter: pad.verticalCenter
                height: 1
                color: win.line
            }
            Rectangle {
                anchors.left: pad.right
                anchors.right: east.left
                anchors.verticalCenter: pad.verticalCenter
                height: 1
                color: win.line
            }
            Rectangle {
                anchors.top: north.bottom
                anchors.bottom: pad.top
                anchors.horizontalCenter: pad.horizontalCenter
                width: 1
                color: win.line
            }
            Rectangle {
                anchors.top: pad.bottom
                anchors.bottom: south.top
                anchors.horizontalCenter: pad.horizontalCenter
                width: 1
                color: win.line
            }

            Rectangle {
                id: pad
                width: Math.min(560, parent.width - west.width - east.width - 72,
                    (parent.height - north.height - south.height - 44) * 1.69)
                height: width / 1.69
                anchors.centerIn: parent
                radius: 20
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
                        property bool selected: zoneEditor.opened && win.side === index
                        property bool active: win.reading.edge === win.sides[index]
                        property int actionIndex: win.actions.indexOf(settings.action)
                        property color hue: actionIndex === 0 && !selected ? win.dim : win.hues[index]
                        width: vertical ? (pad.width - 12) * settings.width / 100 : pad.width - 12
                        height: vertical ? pad.height - 12 : (pad.height - 12) * settings.width / 100
                        x: index === 0 ? pad.width - width - 6 : 6
                        y: index === 2 ? pad.height - height - 6 : 6
                        radius: Math.min(14, width / 2, height / 2)
                        color: Qt.alpha(hue, active ? 0.36 : selected ? 0.20 : hit.containsMouse ? 0.16 : actionIndex === 0 ? 0.035 : 0.09)
                        border.color: Qt.alpha(hue, selected || active ? 0.95 : hit.containsMouse ? 0.7 : 0.26)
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
                            onClicked: win.openZone(strip.index, map.zoneButton(strip.index))
                            ToolTip.visible: containsMouse
                            ToolTip.delay: 300
                            ToolTip.text: win.names[strip.index] + " · " + win.titles[strip.actionIndex]
                        }
                    }
                }
                Canvas {
                    id: trace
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
                            ctx.arc(x, y, 8, 0, 2 * Math.PI);
                            ctx.fill();
                            ctx.strokeStyle = win.ink;
                            ctx.lineWidth = 1.5;
                            ctx.beginPath();
                            ctx.arc(x, y, 13, 0, 2 * Math.PI);
                            ctx.stroke();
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

            ZoneButton {
                id: north
                index: 3
                width: 204
                anchors.bottom: pad.top
                anchors.bottomMargin: 16
                anchors.horizontalCenter: pad.horizontalCenter
            }
            ZoneButton {
                id: west
                index: 1
                width: win.compact ? 160 : 174
                anchors.right: pad.left
                anchors.rightMargin: 16
                anchors.verticalCenter: pad.verticalCenter
            }
            ZoneButton {
                id: east
                index: 0
                width: west.width
                anchors.left: pad.right
                anchors.leftMargin: 16
                anchors.verticalCenter: pad.verticalCenter
            }
            ZoneButton {
                id: south
                index: 2
                width: north.width
                anchors.top: pad.bottom
                anchors.topMargin: 16
                anchors.horizontalCenter: pad.horizontalCenter
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: win.gutter + win.inset
            Layout.rightMargin: win.gutter + win.inset
            Layout.topMargin: 8
            Layout.bottomMargin: 8
            Layout.preferredHeight: win.compact ? 49 : 56
            spacing: 20
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Glyph {
                    symbol: "pulse"
                    tint: win.accent
                }
                Txt {
                    text: win.tr(win.reading.status)
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    font.weight: Font.Medium
                    ToolTip.visible: truncated && statusHover.hovered
                    ToolTip.text: text
                    HoverHandler {
                        id: statusHover
                    }
                }
                Txt {
                    text: win.tr(win.reading.result)
                    Layout.maximumWidth: parent.width * 0.55
                    elide: Text.ElideRight
                    color: win.hues[Math.max(0, win.sides.indexOf(win.reading.edge))]
                    font.weight: Font.DemiBold
                    ToolTip.visible: truncated && resultHover.hovered
                    ToolTip.text: text
                    HoverHandler {
                        id: resultHover
                    }
                }
            }
            GridLayout {
                columns: 3
                Layout.preferredWidth: win.compact ? 370 : 440
                rowSpacing: 7
                columnSpacing: 12
                Repeater {
                    model: [win.tr("Пальцев   " + win.reading.points.length), win.tr("Координата X"), win.tr("Координата Y")]
                    Txt {
                        required property string modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 100
                        text: modelData
                        color: win.dim
                        font.pixelSize: 13
                    }
                }
                ListView {
                    Layout.columnSpan: 3
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(count, 2) * (win.compact ? 22 : 26)
                    clip: true
                    model: Math.max(1, win.reading.points.length)
                    delegate: RowLayout {
                        id: contactRow
                        required property int index
                        width: ListView.view.width
                        height: win.compact ? 22 : 26
                        spacing: 12
                        property var point: win.reading.points[index]
                        Repeater {
                            model: ["", "x", "y"]
                            Txt {
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                Layout.preferredWidth: 100
                                elide: Text.ElideRight
                                font.family: "Adwaita Mono"
                                font.pixelSize: win.compact ? 12 : 14
                                text: !contactRow.point ? "—" : !index ? win.tr("Палец " + (contactRow.index + 1)) :
                                    contactRow.point[modelData].toFixed(1) + "% (" + contactRow.point[index === 1 ? "rawX" : "rawY"] + ")"
                            }
                        }
                    }
                    ScrollBar.vertical: ScrollBar {}
                }
            }
        }
        Divider {}
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: win.gutter
            Layout.rightMargin: win.gutter
            Layout.preferredHeight: win.compact ? 64 : 76
            spacing: 10
            Toggle {
                visible: win.backend.supportsLinuxOptions()
                text: win.tr("Подавлять курсор")
                endAligned: false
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
                visible: win.backend.supportsLinuxOptions()
                Layout.leftMargin: win.compact ? 4 : 15
                text: win.tr("Автозапуск")
                endAligned: false
                checked: win.autoStart
                onClicked: {
                    win.autoStart = checked;
                    win.dirty = true;
                    win.notice = checked ? "При входе без окна" : "Запуск вручную";
                }
                ToolTip.visible: hovered || visualFocus
                ToolTip.text: win.tr("После «Применить» жесты работают при входе и после закрытия окна.\nДля правила доступа к тачпаду потребуется подтверждение администратора.")
            }
            Txt {
                Layout.fillWidth: true
                text: win.tr(win.notice || (win.dirty ? "Есть изменения" : ""))
                color: win.dim
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
                ToolTip.visible: truncated && noteHover.hovered
                ToolTip.text: text
                HoverHandler {
                    id: noteHover
                }
            }
            Cmd {
                text: win.tr("Сбросить")
                onClicked: {
                    win.config = win.backend.initial();
                    win.changedSettings();
                }
            }
            Cmd {
                text: win.tr("Применить")
                primary: true
                onClicked: win.apply()
            }
        }
    }

    Popup {
        id: zoneEditor
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: 400
        height: Math.min(win.height - 2 * win.gutter,
            editorHeader.implicitHeight + settingsColumn.implicitHeight + 2 * padding + spacing)
        padding: 18
        spacing: 12
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        onOpened: {
            let area = scroll.contentItem as Flickable;
            if (area)
                area.contentY = area.originY;
            actionChoice.forceActiveFocus(Qt.TabFocusReason);
        }
        onClosed: {
            if (win.editorTrigger)
                win.editorTrigger.forceActiveFocus(Qt.TabFocusReason);
        }
        background: Rectangle {
            radius: 17
            color: win.color
            border.color: win.line
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.51)
        }
        contentItem: ColumnLayout {
            Accessible.role: Accessible.Dialog
            Accessible.name: win.names[win.side]
            spacing: zoneEditor.spacing
            RowLayout {
                id: editorHeader
                Glyph {
                    symbol: win.icons[win.actions.indexOf(win.zone.action)]
                    tint: win.selectedColor
                }
                Heading {
                    Layout.fillWidth: true
                    text: win.names[win.side]
                }
                Cmd {
                    text: win.tr("Готово")
                    onClicked: zoneEditor.close()
                }
            }
            ScrollView {
                id: scroll
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: availableWidth
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                ColumnLayout {
                    id: settingsColumn
                    width: scroll.availableWidth
                    spacing: win.compact ? 8 : 11
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 7
                        Txt {
                            text: win.tr("Действие")
                            color: win.dim
                            font.pixelSize: 13
                        }
                        Choice {
                            id: actionChoice
                            Layout.fillWidth: true
                            model: win.titles
                            currentIndex: win.actions.indexOf(win.zone.action)
                            symbol: win.icons[currentIndex] || ""
                            Accessible.name: win.tr("Действие")
                            onActivated: i => win.edit("action", win.actions[i])
                        }
                    }
                    Divider {}
                    Tune {
                        caption: win.tr("Ширина зоны")
                        field: "width"
                        low: 2
                        high: 35
                    }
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
                    Divider {
                        visible: win.analog || win.zone.action === "tracks"
                    }
                    Toggle {
                        visible: win.analog
                        text: win.tr("Пошаговый режим")
                        checked: win.zone.stepped
                        onClicked: win.edit("stepped", checked)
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
                    Item {
                        Layout.preferredHeight: win.inset - settingsColumn.spacing
                    }
                }
            }
        }
    }
}
