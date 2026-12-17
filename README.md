# Moonlight stream logging

My Moonlight stream would randomly go bad, and by the time I looked, the evidence was gone. The overlay only shows right now, and the log only gives averages for the whole session.

So I made [a Moonlight patch](https://github.com/JZiegener/moonlight-qt/tree/video-stats-logging) to log the stats every second, and a dashboard to correlate them with network and game stats from the client and server.

![Stream panels](stream.png)
![Network and game panels](network-and-game.png)

Now I can go back to the moment it went bad, see where the frames were lost, change something, and check if it helped.

## Parts

- **Moonlight patch:** logs stream stats every second
- **Alloy on the client:** sends those stats, ping and Wi-Fi
- **Alloy on the server:** sends game frame times, GPU load and Sunshine's log
- **Loki and Prometheus:** store it
- **Grafana:** shows it on one timeline

## Setup

Prerequisites:

- Grafana, Loki, and Prometheus with `--web.enable-remote-write-receiver`
- **Client:** Debian or Ubuntu, with the patched Moonlight
- **Server:** Debian or Ubuntu, with Sunshine. GPU load is AMD only. Game stats from Steam need its system-wide Flatpak from Flathub.
- This repo cloned on both

Steps:

1. In Moonlight, turn on *Settings → Log performance stats while streaming*.
2. On both, copy `settings.env.example` to `settings.env` and set your addresses.
3. Run `sudo client/setup.sh` on the client and `sudo server/setup.sh` on the Sunshine server.
4. Import `dashboard.json` into Grafana.
5. Start Moonlight with `systemd-cat /path/to/moonlight`, so Alloy can read its log.
