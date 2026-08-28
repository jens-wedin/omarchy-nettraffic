import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Live internet throughput for the bar: a sparkline of the last minute or so
// flanked by the current down/up rates, with a longer history chart, peaks,
// and session totals in the popup.
//
// Rates come from the cumulative byte counters in /sys/class/net, sampled by
// `traffic-probe` (see that script for how interfaces are picked). This
// widget only ever takes the difference between two samples, so it never
// needs elevated privileges and costs nothing when the network is idle.
BarWidget {
  id: root
  moduleName: "jenswedin.nettraffic"

  // ---------------------------------------------------------------- settings
  readonly property real sampleInterval: Math.max(0.25, Number(setting("interval", 1)))
  readonly property string ifaceSetting: String(setting("interface", "auto"))
  readonly property string curve: setting("curve", "sqrt") === "linear" ? "linear" : "sqrt"
  readonly property bool showRates: setting("showRates", true) === true
  readonly property int graphWidth: Math.max(20, Number(setting("graphWidth", 52)))

  // Floor for the top of every graph. Without it an idle link scales a few
  // hundred bytes of ARP chatter up to full height and the sparkline reads as
  // a busy connection.
  readonly property real minScale: Math.max(1024, Number(setting("minScale", 65536)))

  readonly property int historySamples: Math.max(8, Math.round(Number(setting("historySeconds", 300)) / sampleInterval))
  readonly property int barSamples: Math.max(6, Math.min(historySamples, Math.round(Number(setting("barSeconds", 45)) / sampleInterval)))

  // ------------------------------------------------------------- live state
  property var rxHistory: []
  property var txHistory: []
  property real rxRate: 0
  property real txRate: 0
  property real sessionRx: 0
  property real sessionTx: 0
  property date sessionStart: new Date()
  property string activeIface: ""
  property bool popupOpen: false

  // Previous cumulative sample. -1 marks "nothing to diff against yet",
  // which is also where we land after a counter reset.
  property real lastTime: -1
  property real lastRx: -1
  property real lastTx: -1

  readonly property var barRx: rxHistory.slice(-barSamples)
  readonly property var barTx: txHistory.slice(-barSamples)
  readonly property real rxPeak: Model.maxOf(rxHistory)
  readonly property real txPeak: Model.maxOf(txHistory)
  readonly property real barScale: Math.max(minScale, Model.maxOf(barRx), Model.maxOf(barTx))
  readonly property real popupScale: Math.max(minScale, rxPeak, txPeak)

  readonly property string ifaceLabel: activeIface === "" || activeIface === "none" ? "no link" : activeIface
  readonly property color rxColor: bar ? bar.barForeground : Color.foreground
  readonly property color txColor: Color.accent

  // ------------------------------------------------------------------- data
  readonly property string pluginDir: String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "")

  function ingest(line) {
    var parts = String(line).replace(/^\s+|\s+$/g, "").split(/\s+/)
    if (parts.length < 4) return

    var time = parseFloat(parts[0])
    var rx = parseFloat(parts[1])
    var tx = parseFloat(parts[2])
    if (!isFinite(time) || !isFinite(rx) || !isFinite(tx)) return

    // Held before the assignment: a changed interface set means the two
    // samples count different NICs, so the pair is not comparable.
    var sameInterfaces = activeIface === parts[3]
    activeIface = parts[3]

    var elapsed = time - lastTime
    // Anything other than the same interfaces counting monotonically upward
    // makes the difference meaningless — a dropped link re-baselines at zero
    // and would otherwise report the NIC's whole lifetime as one second of
    // traffic when it comes back. Record an idle sample and re-baseline
    // instead of drawing a fake spike.
    var usable = lastTime > 0 && sameInterfaces && elapsed > 0.05 && rx >= lastRx && tx >= lastTx

    if (usable) {
      var deltaRx = rx - lastRx
      var deltaTx = tx - lastTx
      rxRate = deltaRx / elapsed
      txRate = deltaTx / elapsed
      sessionRx += deltaRx
      sessionTx += deltaTx
    } else if (lastTime > 0) {
      rxRate = 0
      txRate = 0
    }

    if (lastTime > 0) {
      rxHistory = Model.pushSample(rxHistory, rxRate, historySamples)
      txHistory = Model.pushSample(txHistory, txRate, historySamples)
    }

    lastTime = time
    lastRx = rx
    lastTx = tx
  }

  function resetSession() {
    sessionRx = 0
    sessionTx = 0
    sessionStart = new Date()
  }

  // Restart the probe whenever a setting it was launched with changes, so
  // editing shell.json takes effect without restarting the shell.
  onSampleIntervalChanged: probe.restart()
  onIfaceSettingChanged: probe.restart()

  Process {
    id: probe
    running: true
    command: ["bash", root.pluginDir + "traffic-probe", String(root.sampleInterval), root.ifaceSetting]
    stdout: SplitParser { onRead: function(line) { root.ingest(line) } }

    function restart() {
      root.lastTime = -1
      running = false
      running = true
    }

    // The probe is an infinite loop, so any exit is a failure. Back off a
    // little rather than spinning on a permanently broken command.
    onExited: revive.restart()
  }

  Timer {
    id: revive
    interval: 5000
    onTriggered: if (!probe.running) probe.running = true
  }

  // ------------------------------------------------------------- popup hooks
  // Shape contract for shell summon/hide/toggle routing.
  readonly property bool opened: popupOpen
  function open() { popupOpen = true }
  function close() { popupOpen = false }
  function togglePopup() { popupOpen = !popupOpen }

  implicitWidth: vertical ? barSize : content.implicitWidth + Style.space(12)
  implicitHeight: vertical ? verticalContent.height + Style.space(12) : barSize

  TextMetrics {
    id: rateMetrics
    font.family: root.bar ? root.bar.fontFamily : Style.font.family
    font.pixelSize: Style.font.caption
    // Widest string compactRate can produce, so the label slot is fixed and a
    // changing rate never reflows the widgets beside it.
    text: "888M"
  }

  // ------------------------------------------------------------------ bar UI
  Row {
    id: content
    anchors.centerIn: parent
    spacing: Style.space(5)
    visible: !root.vertical

    Text {
      anchors.verticalCenter: parent.verticalCenter
      width: rateMetrics.width + Style.space(7)
      horizontalAlignment: Text.AlignRight
      text: "↓" + Model.compactRate(root.rxRate)
      color: root.rxColor
      font.family: rateMetrics.font.family
      font.pixelSize: rateMetrics.font.pixelSize
      visible: root.showRates
    }

    TrafficChart {
      anchors.verticalCenter: parent.verticalCenter
      width: root.graphWidth
      height: Math.round(root.barSize * 0.55)
      rxSamples: root.barRx
      txSamples: root.barTx
      capacity: root.barSamples
      scaleMax: root.barScale
      curve: root.curve
      rxColor: root.rxColor
      txColor: root.txColor
    }

    Text {
      anchors.verticalCenter: parent.verticalCenter
      width: rateMetrics.width + Style.space(7)
      text: "↑" + Model.compactRate(root.txRate)
      color: root.txColor
      font.family: rateMetrics.font.family
      font.pixelSize: rateMetrics.font.pixelSize
      visible: root.showRates
    }
  }

  // Vertical bars are 28px wide, which leaves no room for the rate labels, so
  // the chart is rotated to run down the bar and the numbers move into the
  // tooltip and the popup.
  Item {
    id: verticalContent
    anchors.centerIn: parent
    visible: root.vertical
    width: Math.round(root.barSize * 0.55)
    height: root.graphWidth

    TrafficChart {
      anchors.centerIn: parent
      width: verticalContent.height
      height: verticalContent.width
      rotation: 90
      rxSamples: root.barRx
      txSamples: root.barTx
      capacity: root.barSamples
      scaleMax: root.barScale
      curve: root.curve
      rxColor: root.rxColor
      txColor: root.txColor
    }
  }

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

    onClicked: function(mouse) {
      if (mouse.button === Qt.RightButton) root.resetSession()
      else if (mouse.button === Qt.MiddleButton) { if (root.bar) root.bar.run("omarchy-launch-or-focus-tui btop") }
      else root.togglePopup()
    }
    onEntered: if (root.bar) root.bar.showTooltip(root, root.ifaceLabel + "  ↓ " + Model.rate(root.rxRate) + "  ↑ " + Model.rate(root.txRate))
    onExited: if (root.bar) root.bar.hideTooltip(root)
  }

  // ---------------------------------------------------------------- the popup
  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(330))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    readonly property color foreground: root.bar ? root.bar.foreground : Color.foreground
    readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family

    Column {
      id: column
      anchors.fill: parent
      spacing: Style.space(10)

      Row {
        width: parent.width

        Text {
          text: "Net traffic"
          color: popup.foreground
          font.family: popup.fontFamily
          font.pixelSize: Style.font.subtitle
          font.bold: true
          width: parent.width - ifaceText.implicitWidth
          elide: Text.ElideRight
        }

        Text {
          id: ifaceText
          text: root.ifaceLabel
          color: Qt.darker(popup.foreground, 1.5)
          font.family: popup.fontFamily
          font.pixelSize: Style.font.bodySmall
        }
      }

      // Two stacked charts rather than one overlay, so each direction gets
      // its own readable trace. They share `popupScale`, which keeps the
      // relative heights honest between download and upload.
      Repeater {
        model: [
          { label: "Download", glyph: "↓", mode: "rx", accent: false },
          { label: "Upload", glyph: "↑", mode: "tx", accent: true }
        ]

        Column {
          id: series
          required property var modelData
          width: column.width
          spacing: Style.space(3)

          readonly property color seriesColor: modelData.accent ? root.txColor : root.rxColor
          readonly property real current: modelData.accent ? root.txRate : root.rxRate
          readonly property real peak: modelData.accent ? root.txPeak : root.rxPeak

          Row {
            width: parent.width

            Text {
              text: series.modelData.glyph + " " + series.modelData.label
              color: series.seriesColor
              font.family: popup.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              width: parent.width - readout.implicitWidth
              elide: Text.ElideRight
            }

            Text {
              id: readout
              text: Model.rate(series.current) + "   peak " + Model.rate(series.peak)
              color: Qt.darker(popup.foreground, 1.4)
              font.family: popup.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          TrafficChart {
            width: parent.width
            height: Style.space(46)
            rxSamples: root.rxHistory
            txSamples: root.txHistory
            capacity: root.historySamples
            scaleMax: root.popupScale
            curve: root.curve
            mode: series.modelData.mode
            rxColor: root.rxColor
            txColor: root.txColor
            lineWidth: Math.max(1, Style.space(1))
          }
        }
      }

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignRight
        text: Model.windowLabel(root.historySamples * root.sampleInterval)
          + "  ·  top " + Model.rate(root.popupScale)
          + (root.curve === "sqrt" ? "  ·  sqrt scale" : "")
        color: Qt.darker(popup.foreground, 1.7)
        font.family: popup.fontFamily
        font.pixelSize: Style.font.caption
      }

      PanelSeparator { foreground: popup.foreground }

      Row {
        width: parent.width

        Text {
          text: "Session · since " + Qt.formatDateTime(root.sessionStart, "HH:mm")
          color: Qt.darker(popup.foreground, 1.4)
          font.family: popup.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          width: parent.width - sessionTotals.implicitWidth
          elide: Text.ElideRight
        }

        Text {
          id: sessionTotals
          text: "↓ " + Model.bytes(root.sessionRx) + "   ↑ " + Model.bytes(root.sessionTx)
          color: popup.foreground
          font.family: popup.fontFamily
          font.pixelSize: Style.font.caption
        }
      }

      Text {
        width: parent.width
        text: "right-click resets  ·  middle-click opens btop"
        color: Qt.darker(popup.foreground, 1.8)
        font.family: popup.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }
  }
}
