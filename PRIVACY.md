# Unbar privacy note (iOS)

This note describes Unbar for iOS **1.1.0** (build 135).

Unbar is a DNS-tunnel VPN client. There is no account, no sign-up, no
user ID, and no built-in server: you only connect to a server you
added yourself. The app contains no analytics, advertising, or
crash-reporting SDKs and sends no data to the app's author.

## How the iOS app is put together

Unbar on iOS is three parts that share data only with each other,
through the App Group `group.org.breakthebarriers.unbar`:

- the **app**, where you manage servers and settings;
- the **packet tunnel extension** (Network Extension), which runs the
  tunnel itself — iOS shows the VPN indicator while it is connected,
  and you can stop it any time in iOS Settings > VPN;
- the **widget extension** (home-screen widget and Live Activity),
  which only reads the connection state the app and tunnel publish to
  the App Group and shows it.

No other app can read the App Group container. The SOCKS proxy
password and the connection-sharing password are kept in the iOS
**Keychain**, not in settings files, and are never written to logs or
exported configs.

## What the server sees

Like any VPN, the server you connect to sees the destinations of your
traffic. Only connect to a server whose operator you trust. Unbar
ships with no server of its own, so that trust decision is yours.

## What the network sees

The tunnel carries your traffic as DNS queries to your server's zone,
and data comes back inside DNS answers. Anyone watching the network
sees the zone name and the volume and timing of your queries, even
though they cannot see inside the tunnel.

## Config links ask first

Opening an `unbar://` link shows a confirmation with the server's
name, zone, and key fingerprint before anything is added, and the
imported server is never activated automatically. A link cannot
silently switch you to someone else's server.

## Psiphon (optional, off by default)

Psiphon is **off unless you turn it on**. When it is on, your traffic
exits through Psiphon's network from the country you chose (or the
fastest, on Auto), so Psiphon's servers see the destinations of that
traffic, like any VPN. Psiphon carries TCP traffic only. Psiphon
itself connects only inside the Unbar tunnel: your network operator
still sees only DNS queries to your server's zone, and your Unbar
server sees a connection to a Psiphon server, not your destinations.
Until Psiphon connects, traffic is held rather than sent without it.
Iranian sites still connect directly when Iran geo bypass is on.
Psiphon keeps its server list and connection data in the App Group
container on your device.

## Iran geo bypass

Iran geo bypass is **on for a fresh install**; an existing install's
previous choice is not changed. When it is on, `.ir` domains, other
listed Iranian sites and Iranian IPs connect directly instead of
going through the tunnel: the network sees the destination, timing
and (for non-HTTPS traffic) content of those connections, and your
real IP is visible to those sites.

## The app's own traffic

The update check runs only when you tap "Check for update" — never
on its own. While the tunnel is connected, the update check,
subscription refreshes and geo list downloads (the Iranian site and
IP lists for Iran geo bypass, fetched from GitHub, refreshed
automatically when a day old, or manually with "Update geo files")
go **through the tunnel** like the rest of the phone's traffic: the
network sees only DNS queries to your server's zone, and GitHub and
the subscription host see your server's IP, not yours. While disconnected there is no
tunnel, so these requests go out directly and those hosts see your
real IP. Resolver scans and the network test always go out directly,
because they measure the network outside the tunnel.

## Subscription links are bearer credentials

A subscription is just a URL — there is no separate subscription
password — so the link itself is the credential: anyone who has it
can fetch your servers and use the server. Never publish or share
it. Subscription URLs are stored only in the App Group container on
your device. If a link leaks, rotate the server key, which also
renames the subscription file on the server, so the leaked link
stops working.

## Sharing over a hotspot is off by default

If you turn on **Share connection**, other devices on your phone's
hotspot or Wi-Fi can use your tunnel through a proxy port. Only
devices on that local network can reach it (never the mobile-data or
VPN side). A password is required by default; you can turn the
password requirement off for a network you trust, but then anyone on
that network can use your server through your phone. Anyone you give
the password or QR code to can do the same. The app keeps no list of
shared devices.

## What is stored on your device

Your server list, server keys, subscription URLs and settings are
stored only in the App Group container on your device; nothing is
uploaded anywhere. If someone takes your phone and can unlock it,
they can read them — the same as with any VPN app. The app remembers
working resolvers per network; a network is named only by a keyed
hash (a random key made on your phone that never leaves it), never
by its carrier code, gateway, or Wi-Fi name, so the stored names
can't be turned back into networks.

## Diagnostic logs

Diagnostic logs are **off by default**. The shared log kept in the
App Group is capped at 500 entries; with diagnostic logs off, only
error entries are recorded. Logs stay on your device and are never
uploaded anywhere — they leave the phone only if you copy or share
them yourself. Copying or sharing logs scrubs credentials and
subscription links. They do not record the destinations of your
traffic, and the SOCKS password and server key are never logged.

## Permissions

The app asks only for what the tunnel needs: permission to add a VPN
configuration (the packet tunnel extension), and camera access only
to scan a config QR code. There is no location, contacts, photo, or
tracking permission, and no per-app routing on iOS (that is an
enterprise/MDM-only feature).
