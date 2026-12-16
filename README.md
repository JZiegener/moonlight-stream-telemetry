# moonlight-stream-telemetry

My Moonlight stream stuttered over Wi-Fi. NetworkManager kept scanning for other access points, and each scan stalled the link for about 5 seconds. Locking the connection to one access point stopped the scan stalls.

The fix is first. The logging I now use to diagnose streams is below it.

## Fix

Check that you have this problem. Run these in two terminals for 10 minutes and see whether slow replies line up with scans:

```bash
ping -i 0.02 <gateway address>
iw event -t
```

Find your connection name and your access point's BSSID:

```bash
nmcli con show --active
nmcli -f IN-USE,SSID,BSSID,FREQ,SIGNAL dev wifi
```

Lock the connection. This drops Wi-Fi briefly, and the laptop will no longer roam between access points:

```bash
nmcli con modify "<connection>" 802-11-wireless.bssid "<BSSID>"
nmcli con up "<connection>"
```

Undo:

```bash
nmcli con modify "<connection>" 802-11-wireless.bssid ""
nmcli con up "<connection>"
```

## Results

Ping to the gateway at 50 per second, one run each, same room:

| | Before | After |
|---|---|---|
| Idle, 5 min: replies of 50 ms or more | 58 (one burst) | 0 |
| Idle: slowest reply | 123 ms | 28 ms |
| Streaming, 10 min: replies of 50 ms or more | 205 | 22 |
| Streaming: slowest reply | 291 ms | 194 ms |

"After" also has Wi-Fi power saving off. At idle that made no difference on its own. While streaming I only tested the two together, and scans don't explain all of that improvement.

Moonlight's average frame rate was about 60 FPS in both streaming runs. Session averages hide short stalls, which is why I added the logging.

## Logging

Records stream stats, ping and Wi-Fi link state every second. You need a Linux client, Grafana, Loki, and Prometheus running with `--web.enable-remote-write-receiver`.

I run the original versions of these files. The copies here have my addresses and hostnames removed: the Alloy config passes `alloy validate`, and the dashboard hasn't been imported into Grafana yet.

### 1. Patch Moonlight

The patch adds an off-by-default setting that logs one `STATS` line per second. It is not upstream. Install Moonlight's [build dependencies](https://github.com/moonlight-stream/moonlight-qt#building), then:

```bash
git clone https://github.com/moonlight-stream/moonlight-qt.git
cd moonlight-qt
git checkout 460d52ddeaa6380ec4efc86b9480407d69e53c97
git submodule update --init --recursive
git apply /path/to/moonlight-stream-telemetry/patch/video-stats-logging.patch
qmake6 moonlight-qt.pro && make release
```

### 2. Set up Alloy

[Install Alloy](https://grafana.com/docs/alloy/latest/set-up/install/linux/) on the client. The first command overwrites any existing Alloy config. From this repository:

```bash
sudo cp alloy/config.alloy /etc/alloy/config.alloy
sudo tee -a /etc/default/alloy < alloy/alloy.env.example
sudo usermod -aG systemd-journal alloy
```

Set your four addresses in `/etc/default/alloy` (`/etc/sysconfig/alloy` on RPM systems). Then:

```bash
sudo systemctl enable alloy
sudo systemctl restart alloy
journalctl -u alloy -n 30
```

`probe_success` in Prometheus should now return two series. If it returns 0, check that `net.ipv4.ping_group_range` includes Alloy's group.

### 3. Import the dashboard

Import [`grafana/moonlight-stream-quality.json`](grafana/moonlight-stream-quality.json) and pick your data sources and client. The panel descriptions explain how to read each one.

### 4. Stream

Moonlight's output has to reach the journal:

```bash
systemd-cat /path/to/moonlight-qt/app/moonlight
```

Turn on *Settings → Log performance stats while streaming*, start a stream, and check:

```bash
journalctl -f _COMM=moonlight | grep STATS
```

## Limits

- One ping per second misses most isolated 100 ms stalls.
- Lost pings draw as 0 ms on the Ping panel. Check Ping loss next to it.
- During a freeze no stats are logged, and the next line covers a longer window.

## License

GPL-3.0. Built with AI assistance (Claude Code).
