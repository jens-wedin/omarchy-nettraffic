import QtQuick
import "Model.js" as Model

// Throughput graph shared by the bar sparkline and the popup. Samples are
// oldest-first; `capacity` fixes the horizontal step so a freshly started
// widget draws a short trace at the right edge and grows leftward instead of
// stretching two points across the whole width.
Canvas {
  id: root

  property var rxSamples: []
  property var txSamples: []
  property int capacity: 60
  property real scaleMax: 1
  property string curve: "sqrt"

  // "overlay" draws download as a filled area with upload stroked over it —
  // the compact form for the bar. "rx" / "tx" draw a single series, which is
  // what the popup stacks so each direction gets its own label.
  property string mode: "overlay"

  property color rxColor: "#ffffff"
  property color txColor: "#ffffff"
  property real areaAlpha: 0.28
  property real lineWidth: 1

  onRxSamplesChanged: requestPaint()
  onTxSamplesChanged: requestPaint()
  onScaleMaxChanged: requestPaint()
  onCurveChanged: requestPaint()
  onModeChanged: requestPaint()
  onRxColorChanged: requestPaint()
  onTxColorChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()

  function _tint(color, alpha) {
    return Qt.rgba(color.r, color.g, color.b, alpha)
  }

  function _draw(ctx, samples, color, filled) {
    var count = samples.length
    if (count < 1) return

    var slots = Math.max(2, root.capacity)
    var step = root.width / (slots - 1)
    // Right-anchored: the newest sample always sits on the right edge.
    var firstX = root.width - (count - 1) * step
    // A half-pixel inset keeps the flat baseline and the peak of a
    // full-height sample inside the canvas instead of half-clipped.
    var top = root.lineWidth / 2
    var bottom = root.height - root.lineWidth / 2
    var span = bottom - top

    function pointX(i) { return firstX + i * step }
    function pointY(i) { return bottom - Model.normalize(samples[i], root.scaleMax, root.curve) * span }

    if (filled) {
      ctx.beginPath()
      ctx.moveTo(pointX(0), bottom)
      for (var f = 0; f < count; f++) ctx.lineTo(pointX(f), pointY(f))
      ctx.lineTo(pointX(count - 1), bottom)
      ctx.closePath()
      ctx.fillStyle = root._tint(color, root.areaAlpha)
      ctx.fill()
    }

    ctx.beginPath()
    for (var i = 0; i < count; i++) {
      if (i === 0) ctx.moveTo(pointX(i), pointY(i))
      else ctx.lineTo(pointX(i), pointY(i))
    }
    ctx.strokeStyle = color
    ctx.lineWidth = root.lineWidth
    ctx.lineJoin = "round"
    ctx.lineCap = "round"
    ctx.stroke()
  }

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()
    ctx.clearRect(0, 0, width, height)

    if (mode === "tx") {
      _draw(ctx, txSamples, txColor, true)
      return
    }
    if (mode === "rx") {
      _draw(ctx, rxSamples, rxColor, true)
      return
    }

    // Overlay: upload is usually the smaller of the two, so it rides on top
    // of the download area as a bare line rather than a second fill. Held
    // just under full opacity so the accent line reads as an overlay on the
    // download trace rather than as the widget's primary signal.
    _draw(ctx, rxSamples, rxColor, true)
    _draw(ctx, txSamples, _tint(txColor, 0.75), false)
  }
}
