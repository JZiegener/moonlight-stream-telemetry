# moonlight-stream-telemetry

Find out why a [Moonlight](https://github.com/moonlight-stream/moonlight-qt) stream stuttered, after it happened.

Moonlight's performance overlay is live only, and its log has just averages for the whole session. This records the stream, the ping and the Wi-Fi link every second, and shows them on one Grafana timeline, so a stutter can be matched to its cause.

## What it found

The stutter that prompted this wasn't caused by Moonlight. Two changes to the laptop's Wi-Fi connection fixed most of it:

- **Background scans.** NetworkManager was looking for a better access point about every 5 minutes. Each scan stalled the link for around 5 seconds, with replies taking 100 ms or more.
- **The fix.** Lock the connection to one access point, and turn Wi-Fi power saving off.

Ping to the gateway, 50 probes per second, same room and signal level:

| | Before | After |
|---|---|---|
| Idle, 5 min: replies of 50 ms or more | 58 | 0 |
| Idle: slowest reply | 123 ms | 28 ms |
| Streaming, 10 min: replies of 50 ms or more | 205 | 22 |
| Streaming: 99th percentile | 41 ms | 15 ms |

Each column is a single run. In a separate test, turning off power saving alone made no measurable difference, so the access point lock did the work. Short spikes remain under load.

```bash
nmcli con modify "<connection>" 802-11-wireless.bssid "<access point BSSID>" 802-11-wireless.powersave disable
nmcli con up "<connection>"
```

The catch: a locked connection no longer roams between access points. To undo it, set `bssid` to `""` and `powersave` to `default`.

## How it works

```mermaid
flowchart LR
    M[Patched Moonlight] -- one STATS line per second --> J[systemd journal]
    J --> A[Grafana Alloy on the client]
    W[Wi-Fi link] --> A
    P[Ping: gateway and streaming host] --> A
    A -- logs --> L[Loki]
    A -- metrics --> R[Prometheus]
    L --> G[Grafana dashboard]
    R --> G
```

- [`patch/video-stats-logging.patch`](patch/video-stats-logging.patch) adds an option to Moonlight, off by default, that logs frames received, rendered and dropped, bitrate, round trip, and decode, queue and render times once per second. It isn't part of Moonlight.
- [`alloy/config.alloy`](alloy/config.alloy) collects everything on the client and pushes it out. Nothing on the client listens on the network.
- [`grafana/moonlight-stream-quality.json`](grafana/moonlight-stream-quality.json) is the dashboard.

## Set it up

You need a Linux client, and Grafana with Loki and Prometheus. Prometheus must run with `--web.enable-remote-write-receiver`.

**1. Build the patched Moonlight.** The patch is against commit `460d52dd`. Install the [build dependencies](https://github.com/moonlight-stream/moonlight-qt#building) first.

```bash
git clone https://github.com/moonlight-stream/moonlight-qt.git
cd moonlight-qt
git checkout 460d52ddeaa6380ec4efc86b9480407d69e53c97
git submodule update --init --recursive
git apply /path/to/moonlight-stream-telemetry/patch/video-stats-logging.patch
qmake6 moonlight-qt.pro && make release
```

**2. Configure Alloy.** [Install it](https://grafana.com/docs/alloy/latest/set-up/install/linux/), then, from this repository:

```bash
sudo cp alloy/config.alloy /etc/alloy/config.alloy
cat alloy/alloy.env.example | sudo tee -a /etc/default/alloy   # then edit the addresses there
sudo usermod -aG systemd-journal alloy
sudo systemctl restart alloy
```

This replaces any Alloy configuration already on the client. On RPM-based systems the environment file is `/etc/sysconfig/alloy`.

**3. Import the dashboard** in Grafana and choose your Prometheus, Loki and client at the top.

**4. Stream.** Turn on *Settings → Log performance stats while streaming*, and start Moonlight so its output goes to the journal:

```bash
systemd-cat ./app/moonlight
```

To check that stats are being written: `journalctl -f _COMM=moonlight | grep STATS`

## Reading the dashboard

| What you see | Likely cause |
|---|---|
| Gateway ping spikes along with the streaming host's | The Wi-Fi hop |
| Only the streaming host's ping spikes | The host, or the wired path to it |
| Seconds-long bursts of slow ping at regular intervals | Background Wi-Fi scans |
| Received frame rate steady, rendered frame rate dips | The client |
| Wi-Fi link rate drops while the signal holds steady | Interference |

## Limits

- One ping per second misses most isolated 100 ms stalls. Multi-second bursts show up.
- Moonlight closes a stats window only when a frame arrives. During a freeze nothing is logged, and the next window is longer.
- Host latency reads 0 when the streaming host doesn't report it.
- An unpatched Moonlight still records sessions and dropped-frame events, but not the per-second stats.

## License

GPL-3.0, the same as Moonlight. Built with AI assistance (Claude Code).
