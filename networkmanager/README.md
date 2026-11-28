# networkmanager

NetworkManager drop-ins copied into `/etc/NetworkManager/conf.d/` by `install.sh`.
`dispatcher.d/` is **optional**: installed only by
`optional-scripts/wifi-off-when-wired.sh`.

## Files

| File | Purpose |
|------|---------|
| `mac-random.conf` | Generated MAC address (WiFi per network, ethernet per profile) instead of the hardware one |
| `hide-hostname.conf` | Do not send the hostname to the router over DHCP |
| `dispatcher.d/70-wifi-off-when-wired` | WiFi radio off while a cable is connected, on otherwise |

## mac-random.conf

- `wifi.cloned-mac-address=stable` — each network sees a different, generated MAC,
  so the laptop cannot be tracked across networks. The hardware MAC is never sent.
- `ethernet.cloned-mac-address=stable` — same for wired profiles. `${NETWORK_SSID}`
  falls back to the profile UUID there, so each wired profile keeps its own MAC.
- `connection.stable-id=${NETWORK_SSID}` — the MAC is derived from the SSID instead
  of the profile UUID, so forgetting a network and reconnecting keeps the same MAC
  (same DHCP lease, captive portals still recognize the device).

The generated MAC is a hash of `/var/lib/NetworkManager/secret_key` plus the SSID.
Losing that file (reinstall, wiping `/var/lib`) changes the MAC on every network.
Back it up to keep the same MACs across installs.

To keep the hardware MAC on one network (e.g. one that filters by registered MAC):

```sh
nmcli connection modify "<name>" 802-11-wireless.cloned-mac-address permanent
```

## hide-hostname.conf

Global default for `ipv4/ipv6.dhcp-send-hostname`: the DHCP request carries no
hostname (option 12), so the router lists the machine by IP/MAC instead of its
name. Applies to every profile left at `-1 (default)`, including new ones created
by `wifi`. The router keeps the name it already learned until the lease expires.

To send it on one network:

```sh
nmcli connection modify "<name>" ipv4.dhcp-send-hostname yes ipv6.dhcp-send-hostname yes
```

## dispatcher.d/70-wifi-off-when-wired

Runs on every NetworkManager event. If any physical ethernet device has link
carrier (cable plugged in, read from `/sys/class/net/*/carrier`), it runs
`nmcli radio wifi off`. Otherwise it re-checks carrier once a second for up to
10 s and, if no cable shows up, runs `nmcli radio wifi on`. No-op when the radio
is already in the wanted state. Each change (or failure) is logged:

```sh
journalctl -t wifi-off-when-wired
```

Checking the real state on every event (not only ethernet up/down) covers booting
without the cable after a wired shutdown, where NetworkManager restores the radio
as off and no ethernet event ever fires.

Carrier is used instead of the NetworkManager `connected` state because at boot
the wired device stays in `connecting` while DHCP runs (30+ s here), which used
to turn the radio on until the lease arrived. The grace period covers the few
seconds the link takes to negotiate.

To use WiFi while wired, unplug the cable: a manual `nmcli radio wifi on` lasts
only until the next network event. Install or uninstall with
`bash ~/arch-config/optional-scripts/wifi-off-when-wired.sh`.

## Activating without dropping the connection

```sh
sudo nmcli general reload conf
```

Only re-reads config. The new MAC applies on the next activation of each network.
