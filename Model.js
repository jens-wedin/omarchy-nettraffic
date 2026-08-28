.pragma library

// Formatting and scaling helpers for the traffic widget. Kept out of the QML
// so the bar label, the tooltip, and the popup all read a rate the same way.

var UNITS = ["B", "K", "M", "G", "T"]
var LONG_UNITS = ["B", "KB", "MB", "GB", "TB"]

function _scaled(bytes) {
  var value = Number(bytes)
  if (!isFinite(value) || value <= 0) return { value: 0, unit: 0 }
  var unit = 0
  while (value >= 1024 && unit < UNITS.length - 1) {
    value /= 1024
    unit++
  }
  return { value: value, unit: unit }
}

// Significant digits chosen so the string never exceeds four characters:
// "999", "47.2" would be five with a unit, so ten and up loses the decimal.
function _digits(value) {
  if (value >= 100) return 0
  if (value >= 10) return 0
  return 1
}

// Compact form for the bar, e.g. "1.2M", "47K", "0B". Right-aligned in a
// fixed-width slot by the caller so a changing rate never reflows the bar.
function compactRate(bytesPerSecond) {
  var s = _scaled(bytesPerSecond)
  if (s.value === 0) return "0" + UNITS[0]
  return s.value.toFixed(_digits(s.value)) + UNITS[s.unit]
}

// Full form for the popup and tooltip, e.g. "1.24 MB/s".
function rate(bytesPerSecond) {
  var s = _scaled(bytesPerSecond)
  if (s.value === 0) return "0 B/s"
  var digits = s.value >= 100 ? 0 : (s.value >= 10 ? 1 : 2)
  return s.value.toFixed(digits) + " " + LONG_UNITS[s.unit] + "/s"
}

// Cumulative totals, e.g. "4.21 GB".
function bytes(total) {
  var s = _scaled(total)
  if (s.value === 0) return "0 B"
  var digits = s.value >= 100 ? 0 : (s.value >= 10 ? 1 : 2)
  return s.value.toFixed(digits) + " " + LONG_UNITS[s.unit]
}

function maxOf(samples) {
  var max = 0
  for (var i = 0; i < samples.length; i++) {
    if (samples[i] > max) max = samples[i]
  }
  return max
}

// Duration label for a graph's x-axis, e.g. "last 45s" / "last 5 min".
function windowLabel(seconds) {
  if (seconds < 90) return "last " + Math.round(seconds) + "s"
  var minutes = seconds / 60
  if (minutes < 90) return "last " + (minutes < 10 ? minutes.toFixed(minutes % 1 ? 1 : 0) : Math.round(minutes)) + " min"
  return "last " + (seconds / 3600).toFixed(1) + " h"
}

// Where a sample sits between the baseline and the top of the graph, 0..1.
//
// Throughput is spiky by nature: one 40 MB/s burst inside an otherwise idle
// minute flattens every other sample against the baseline under a linear
// scale. The sqrt curve keeps the tall spike tallest while leaving the small
// stuff readable, which is what a glanceable sparkline is for. Set
// `curve: "linear"` in shell.json for a proportional graph instead.
function normalize(value, scaleMax, curve) {
  if (!(scaleMax > 0)) return 0
  var fraction = value / scaleMax
  if (fraction <= 0) return 0
  if (fraction > 1) fraction = 1
  return curve === "linear" ? fraction : Math.sqrt(fraction)
}

// Append to a fixed-length ring, returning a new array so QML property
// bindings on the history actually re-evaluate.
function pushSample(samples, value, capacity) {
  var next = samples.slice()
  next.push(value)
  while (next.length > capacity) next.shift()
  return next
}
