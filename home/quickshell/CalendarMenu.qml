// The day: its date and the time, a Monday-first German calendar and the
// picked day's CalDAV agenda beside it. The buttons named after the
// neighbouring months, the wheel, or a click on one of their days turn the
// month.

import Quickshell
import QtQuick
import QtQuick.Layouts

MenuPage {
    id: menu

    name: "clock"

    SystemClock {
        id: clock
        precision: SystemClock.Hours
    }
    // The time of day, only while it shows.
    SystemClock {
        id: minutes
        precision: SystemClock.Minutes
        enabled: menu.active
    }

    readonly property date today: clock.date

    property int viewYear
    property int viewMonth
    property date selected: today

    readonly property bool viewingToday:
        viewYear === today.getFullYear() && viewMonth === today.getMonth()

    Component.onCompleted: showToday()

    // Return to the current day each time the calendar opens.
    onActiveChanged: {
        if (!active) return;
        showToday();
        Agenda.refreshIfStale();
    }

    function showToday() {
        viewYear = today.getFullYear();
        viewMonth = today.getMonth();
        selected = today;
    }

    // Date normalises month overflow across year boundaries.
    function showMonth(delta) {
        const moved = new Date(viewYear, viewMonth + delta, 1);
        viewYear = moved.getFullYear();
        viewMonth = moved.getMonth();
    }

    function pick(day) {
        selected = day;
        viewYear = day.getFullYear();
        viewMonth = day.getMonth();
    }

    function isSameDay(a, b) {
        return a.getFullYear() === b.getFullYear()
            && a.getMonth() === b.getMonth()
            && a.getDate() === b.getDate();
    }

    function timeOf(day) {
        return Qt.formatTime(day, "HH:mm");
    }

    // The ISO week: the one that holds the day's Thursday.
    function week(day) {
        const thursday = new Date(day.getFullYear(), day.getMonth(), day.getDate() + 3 - (day.getDay() + 6) % 7);
        const first = new Date(thursday.getFullYear(), 0, 4);
        return 1 + Math.round(((thursday - first) / 86400000 - 3 + (first.getDay() + 6) % 7) / 7);
    }

    // Rotate the Sunday-based JS weekday to a Monday-first grid.
    readonly property int leading:
        (new Date(viewYear, viewMonth, 1).getDay() + 6) % 7

    readonly property int columns: 7

    // Keep six rows so the panel never changes its size between months.
    readonly property int weeks: 6

    readonly property int cellWidth: 34
    readonly property int cellHeight: 24

    readonly property int dateHeight: 44
    readonly property int headerHeight: Tokens.size.control
    readonly property int weekdayHeight: 18
    readonly property int gap: Tokens.spacing.small

    readonly property int gridWidth: columns * cellWidth
    readonly property int gridHeight:
        dateHeight + gap + headerHeight + gap + weekdayHeight + weeks * cellHeight

    readonly property int agendaWidth: 270
    readonly property int rowHeight: 34
    readonly property int rowGap: Tokens.spacing.extraSmall
    readonly property int maxRows: 4

    readonly property var dayEvents: Agenda.eventsOn(selected)
    readonly property var shownEvents: dayEvents.slice(0, maxRows)
    readonly property int hiddenEvents: dayEvents.length - shownEvents.length
    // Today's event that runs or comes next.
    readonly property var nextEvent: isSameDay(selected, today)
        ? dayEvents.find(e => !e.allDay && e.end > minutes.date) ?? null : null

    contentWidth: gridWidth + Tokens.spacing.extraLarge + agendaWidth
    contentHeight: gridHeight

    maxContentHeight: contentHeight

    readonly property var weekdayNames: ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
    readonly property var weekdayLong: [
        "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"
    ]

    readonly property var monthNames: [
        "Januar", "Februar", "März", "April", "Mai", "Juni",
        "Juli", "August", "September", "Oktober", "November", "Dezember"
    ]

    // One beat for what pulses here: the colon, the days with events, what is next.
    property real phase: 0
    NumberAnimation on phase {
        from: 0
        to: 1
        duration: 2000
        loops: Animation.Infinite
        running: menu.active
    }
    function swing(offset) {
        return 0.5 + 0.5 * Math.sin((phase + offset) * 2 * Math.PI);
    }

    RowLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.extraLarge

        ColumnLayout {
            Layout.preferredWidth: menu.gridWidth
            Layout.fillHeight: true
            spacing: 0

            // The picked day; a click brings today back.
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: menu.dateHeight

                Text {
                    id: dayNumber
                    anchors.verticalCenter: parent.verticalCenter
                    text: String(menu.selected.getDate()).padStart(2, "0")
                    color: Theme.textBright
                    font.family: Theme.fontFamily
                    font.pixelSize: 38
                    font.bold: true
                }
                Label {
                    anchors.left: dayNumber.right
                    anchors.leftMargin: Tokens.spacing.small
                    y: 9
                    text: menu.weekdayLong[(menu.selected.getDay() + 6) % 7].toUpperCase()
                    font.bold: true
                    font.letterSpacing: 1
                    color: menu.isSameDay(menu.selected, menu.today) ? Ink.mark : Ink.text
                }
                Label {
                    anchors.left: dayNumber.right
                    anchors.leftMargin: Tokens.spacing.small
                    y: 25
                    text: (menu.monthNames[menu.selected.getMonth()].slice(0, 3) + " "
                        + menu.selected.getFullYear() + " · KW " + menu.week(menu.selected)).toUpperCase()
                    font.pixelSize: 9
                    font.letterSpacing: 1
                    color: Ink.dim
                }

                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter

                    Repeater {
                        model: [Qt.formatTime(minutes.date, "HH"), ":", Qt.formatTime(minutes.date, "mm")]

                        Text {
                            required property string modelData
                            text: modelData
                            color: Theme.textBright
                            opacity: modelData === ":" ? 0.35 + 0.65 * menu.swing(0) : 1
                            font.family: Theme.fontFamily
                            font.pixelSize: 20
                            font.bold: true
                        }
                    }
                }

                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: menu.showToday() }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: menu.gap
                Layout.preferredHeight: menu.headerHeight
                spacing: Tokens.spacing.extraSmall

                Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: Tokens.spacing.small
                    text: menu.monthNames[menu.viewMonth] + " " + menu.viewYear
                    font.pixelSize: Tokens.fontSize.normal
                    font.bold: true
                    elide: Text.ElideRight
                }

                HudButton {
                    text: menu.monthNames[(menu.viewMonth + 11) % 12].slice(0, 3)
                    running: menu.active
                    onClicked: menu.showMonth(-1)
                }
                HudButton {
                    text: menu.monthNames[(menu.viewMonth + 1) % 12].slice(0, 3)
                    running: menu.active
                    onClicked: menu.showMonth(1)
                }
            }

            Row {
                Layout.topMargin: menu.gap
                Layout.preferredHeight: menu.weekdayHeight

                Repeater {
                    model: menu.weekdayNames

                    Label {
                        required property string modelData

                        width: menu.cellWidth
                        height: menu.weekdayHeight
                        text: modelData.toUpperCase()
                        font.pixelSize: 9
                        font.letterSpacing: 1
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        color: Ink.dim
                    }
                }
            }

            Grid {
                columns: menu.columns

                WheelHandler {
                    onWheel: event => menu.showMonth(event.angleDelta.y < 0 ? 1 : -1)
                }

                Repeater {
                    model: menu.columns * menu.weeks

                    Item {
                        id: cell

                        required property int index

                        readonly property date day: new Date(
                            menu.viewYear, menu.viewMonth, 1 - menu.leading + index)

                        readonly property bool inMonth:
                            day.getMonth() === menu.viewMonth
                        readonly property bool isToday: menu.isSameDay(day, menu.today)
                        readonly property bool isSelected: menu.isSameDay(day, menu.selected)
                        readonly property bool busy: Agenda.eventsOn(day).length > 0

                        width: menu.cellWidth
                        height: menu.cellHeight

                        // The picked day is a button under the lit block.
                        Rectangle {
                            x: 2
                            y: 1
                            width: parent.width - 4
                            height: parent.height - 2
                            radius: 6
                            color: Qt.alpha(Theme.background, cell.isSelected ? 0.35 : cellHover.hovered ? 0.3 : 0)
                            Behavior on color { CAnim { motion: Motion.fastEffect } }
                        }
                        Cut {
                            x: 2
                            y: 1
                            width: parent.width - 4
                            height: parent.height - 2
                            radius: 6
                            corner: 9
                            shown: cell.isSelected
                            running: menu.active
                        }

                        Label {
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: cell.busy ? -2 : 0
                            text: cell.day.getDate()
                            font.bold: cell.isToday || cell.isSelected
                            color: cell.isSelected ? Ink.marked
                                 : cell.isToday ? Ink.mark
                                 : cellHover.hovered ? Theme.textBright
                                 : cell.inMonth ? Ink.text
                                 : Ink.faint

                            Behavior on color { CAnim { motion: Motion.fastEffect } }
                        }

                        // A dot that swells marks days that have events.
                        Rectangle {
                            readonly property real size: 3 + 1.4 * menu.swing(-cell.index * 0.07)
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: parent.height - 5 - size / 2
                            width: size
                            height: size
                            radius: size / 2
                            visible: cell.busy
                            color: cell.isSelected ? Ink.marked : Qt.alpha(Ink.text, cell.inMonth ? 1 : 0.45)
                        }

                        HoverHandler {
                            id: cellHover
                            cursorShape: Qt.PointingHandCursor
                        }
                        TapHandler { onTapped: menu.pick(cell.day) }
                    }
                }
            }
        }

        ColumnLayout {
            Layout.preferredWidth: menu.agendaWidth
            Layout.fillHeight: true
            spacing: menu.gap

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: menu.dateHeight
                spacing: Tokens.spacing.large

                Readout {
                    value: String(menu.dayEvents.length).padStart(2, "0")
                    caption: menu.dayEvents.length === 1 ? "event" : "events"
                    size: 22
                }
                Readout {
                    visible: menu.nextEvent !== null
                    value: menu.nextEvent ? menu.timeOf(menu.nextEvent.start) : ""
                    caption: menu.nextEvent && menu.nextEvent.start <= minutes.date ? "now" : "next"
                    size: 22
                    tint: Ink.mark
                }
                Item { Layout.fillWidth: true }
                SyncMark {
                    Layout.alignment: Qt.AlignTop
                    working: Agenda.syncing
                    failed: Agenda.failed
                    onTriggered: Agenda.refresh()
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: menu.rowGap

                Repeater {
                    model: menu.shownEvents

                    Item {
                        id: row

                        required property var modelData
                        required property int index

                        readonly property string link: modelData.meeting || modelData.url || ""
                        readonly property bool joinable: modelData.meeting !== null
                        readonly property bool past: modelData.end <= minutes.date
                        // The model hands each row a copy of its event.
                        readonly property bool next: menu.nextEvent !== null && modelData.uid === menu.nextEvent.uid
                            && modelData.start.getTime() === menu.nextEvent.start.getTime()

                        Layout.fillWidth: true
                        Layout.preferredHeight: menu.rowHeight

                        opacity: 0
                        Component.onCompleted: entry.start()
                        Anim {
                            id: entry
                            target: row; property: "opacity"
                            to: 1; motion: Motion.effect
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: 6
                            color: Qt.alpha(Theme.background, rowHover.hovered && row.link !== "" ? 0.3 : 0)
                            Behavior on color { CAnim { motion: Motion.fastEffect } }
                        }

                        HoverHandler {
                            id: rowHover
                            cursorShape: row.link !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor
                        }
                        TapHandler { onTapped: Agenda.open(row.link) }

                        // What is next sends out rings.
                        Item {
                            x: 6
                            y: 11
                            visible: row.next

                            Rectangle {
                                readonly property real size: 5 + 9 * menu.phase
                                x: -size / 2
                                y: -size / 2
                                width: size
                                height: size
                                radius: size / 2
                                color: Qt.alpha(Ink.mark, 0.8 * (1 - menu.phase))
                            }
                            Rectangle { x: -2.5; y: -2.5; width: 5; height: 5; radius: 2.5; color: Ink.mark }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: Tokens.spacing.extraSmall
                            spacing: Tokens.spacing.small

                            ColumnLayout {
                                Layout.preferredWidth: 40
                                spacing: 0

                                Label {
                                    text: row.modelData.allDay ? "all day" : menu.timeOf(row.modelData.start)
                                    font.bold: true
                                    font.pixelSize: row.modelData.allDay ? Tokens.fontSize.small : Tokens.fontSize.smaller
                                    color: Qt.alpha(row.next ? Ink.mark : Theme.textBright, row.past ? 0.6 : 1)
                                }
                                Label {
                                    visible: !row.modelData.allDay
                                    text: menu.timeOf(row.modelData.end)
                                    color: Ink.dim
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                Label {
                                    Layout.fillWidth: true
                                    text: row.modelData.summary
                                    font.bold: row.next
                                    elide: Text.ElideRight
                                    color: Qt.alpha(rowHover.hovered && row.link !== "" ? Theme.textBright : Ink.text,
                                                    row.past ? 0.6 : 1)
                                }
                                Label {
                                    Layout.fillWidth: true
                                    visible: text !== ""
                                    text: row.modelData.location
                                    elide: Text.ElideRight
                                    color: Ink.dim
                                }
                            }

                            // Only a sign of what a click on the row opens: a
                            // handler of its own here would open it a second time.
                            Icon {
                                Layout.rightMargin: Tokens.spacing.extraSmall
                                visible: row.link !== ""
                                text: String.fromCodePoint(
                                    row.joinable ? 0xf0567    // md-video
                                                 : 0xf03cc)   // md-open-in-new
                                color: row.joinable && !row.past ? Ink.mark
                                    : Qt.alpha(rowHover.hovered ? Theme.textBright : Ink.text, 0.7)
                                opacity: row.joinable && row.next ? 0.5 + 0.5 * menu.swing(0.25) : 1
                            }
                        }
                    }
                }

                Label {
                    Layout.fillWidth: true
                    Layout.preferredHeight: menu.rowHeight
                    verticalAlignment: Text.AlignVCenter
                    leftPadding: 16
                    visible: menu.dayEvents.length === 0
                    color: Ink.dim
                    text: Agenda.failed && Agenda.events.length === 0
                        ? "sync failed" : "no events"
                }

                Label {
                    Layout.fillWidth: true
                    visible: menu.hiddenEvents > 0
                    leftPadding: 16
                    color: Ink.dim
                    text: "+" + menu.hiddenEvents + " more"
                }
            }

            Item { Layout.fillHeight: true }
        }
    }
}
