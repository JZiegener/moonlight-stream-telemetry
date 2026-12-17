# Moonlight stream logging

My Moonlight stream would randomly go bad, and by the time I looked, the evidence was gone. The overlay only shows right now, and the log only gives averages for the whole session.

So I made a Moonlight patch to log the stats every second:

```
STATS ... received=60 decoded=60 rendered=60 network_dropped=0 pacer_dropped=0 ... rtt_ms=1 ... decode_avg_ms=0.43 ...
```

and a dashboard to collect the data and correlate it with the client's Wi-Fi stats and ping to the host:

![Stream panels](stream.png)
![Network and game panels](network-and-game.png)

Now I can go back to the moment it went bad, see whether the network or my laptop dropped the frames, change something, and check if it helped.

[The Moonlight patch](https://github.com/JZiegener/moonlight-qt/tree/video-stats-logging) is 76 lines and off by default. The rest is an [Alloy config](alloy/config.alloy) and a [Grafana dashboard](grafana/moonlight-stream-quality.json).

GPL-3.0
