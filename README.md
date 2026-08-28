# Net traffic

A bar widget for the [Omarchy](https://omarchy.org/) shell showing internet
throughput over time: a live sparkline of the last ~45 seconds flanked by the
current down/up rates, and a popup with a 5-minute history chart, peak rates,
and session totals.

<img src="docs/bar.png" alt="The widget in the bar: a download rate, a sparkline, an upload rate" width="290">

<img src="docs/popup.png" alt="The popup: separate download and upload charts, peak rates, and session totals" width="654">

No extra packages, no daemon, no elevated privileges — it reads counters the
kernel already keeps.

## Install

```bash
omarchy plugin add https://github.com/jens-wedin/omarchy-nettraffic.git --enable --yes
```

That clones into `~/.config/omarchy/plugins/jenswedin.nettraffic/` and drops the
widget into the right-hand section of the bar. Move it with
`omarchy bar move jenswedin.nettraffic --section center`, and update it later
with `omarchy plugin update jenswedin.nettraffic`.

> Plugins run as unsandboxed code inside `omarchy-shell`. It is a short read —
> `BarWidget.qml`, `TrafficChart.qml`, `Model.js`, and the `traffic-probe`
> shell script are the whole thing.

Requires Omarchy 4.x (the Quickshell-based shell).

## Interactions

| Input | Effect |
|---|---|
| left click | open/close the history popup |
| right click | reset the session totals |
| middle click | open `btop` |
| hover | tooltip with the interface and both rates |

## How it reads the network

`traffic-probe` samples the cumulative byte counters in
`/sys/class/net/<if>/statistics/` once a second and prints them; the widget
takes the difference between consecutive samples to get a rate. Everything in
the probe runs on bash builtins except the interval sleep, so a 1 Hz sample
costs one fork per second.

`interface: "auto"` (the default) tracks every **physical** NIC that is
currently up. Physical means the interface has a `/sys/class/net/<if>/device`
link, which is what separates a real card from `lo`, `docker0`, `br-*`,
`veth*`, `tun*`, `wg*`, and `tailscale0`. Those virtual devices carry the same
bytes a second time, so counting them would double every VPN'd or containerised
transfer. The list is re-resolved every 10 seconds, so unplugging ethernet or
joining Wi-Fi moves the graph over on its own, and samples that straddle an
interface change are discarded rather than diffed — otherwise a link that drops
and returns would report the NIC's whole lifetime as one second of traffic.

## Settings

Set these inline on the widget's entry in `~/.config/omarchy/shell.json`:

```json
{ "id": "jenswedin.nettraffic", "barSeconds": 60, "curve": "linear" }
```

| Key | Default | Meaning |
|---|---|---|
| `interface` | `"auto"` | `"auto"`, or a comma-separated list such as `"wlp4s0,enp0s31f6"` |
| `interval` | `1` | seconds between samples |
| `historySeconds` | `300` | popup history window |
| `barSeconds` | `45` | bar sparkline window |
| `graphWidth` | `52` | bar sparkline width in px |
| `showRates` | `true` | show the rate labels beside the bar sparkline |
| `curve` | `"sqrt"` | `"sqrt"` or `"linear"` — see below |
| `minScale` | `65536` | lowest possible graph top, in bytes/s |

**`curve`.** Throughput is spiky: one 40 MB/s burst inside an otherwise idle
minute flattens every other sample against the baseline under a linear scale.
The default `sqrt` curve keeps the tall spike tallest while leaving the small
stuff readable, which is what a glanceable sparkline is for. Set `"linear"` for
a proportional graph — the popup footer says which one is in effect.

**`minScale`.** The floor for the top of every graph. Without it an idle link
scales a few hundred bytes of ARP chatter up to full height, and the sparkline
reads as a busy connection.

The widget restarts the probe by itself whenever `interval` or `interface`
changes, so those take effect on save along with everything else.

Vertical bars are 28px wide, which leaves no room for the rate labels, so there
the chart is rotated to run down the bar (newest at the bottom) and the numbers
live in the tooltip and the popup.

## Hacking on it

```bash
git clone https://github.com/jens-wedin/omarchy-nettraffic.git
```

Point the shell at your checkout by cloning it straight into
`~/.config/omarchy/plugins/jenswedin.nettraffic/`, then:

```bash
omarchy restart shell
```

Edits to the QML need that restart. `omarchy-shell shell rescanPlugins`
re-instantiates the widget — state resets, popups close — but keeps serving the
previously compiled component, so a changed `BarWidget.qml` will look like it
did not take.

| File | What it is |
|---|---|
| `manifest.json` | plugin declaration, defaults, and settings schema |
| `traffic-probe` | the sampler; prints `<epoch> <rx> <tx> <ifaces>` per interval |
| `BarWidget.qml` | the widget: sampling, state, bar layout, popup |
| `TrafficChart.qml` | the graph, shared by the bar sparkline and the popup |
| `Model.js` | rate/byte formatting and the graph's scaling curve |

## License

MIT — see [LICENSE](LICENSE).
