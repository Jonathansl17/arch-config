# networkmanager

NetworkManager drop-ins copied into `/etc/NetworkManager/conf.d/` by `install.sh`.

## Files

| File | Purpose |
|------|---------|
| `mac-random.conf` | Generated MAC address (WiFi per network, ethernet per profile) instead of the hardware one |
| `hide-hostname.conf` | Do not send the hostname to the router over DHCP |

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

## Activating without dropping the connection

```sh
sudo nmcli general reload conf
```

Only re-reads config. The new MAC applies on the next activation of each network.
