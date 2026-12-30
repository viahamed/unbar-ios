# Third-party components

Unbar's own code is licensed under the GNU General Public License v3.0
(GPL-3.0, see `LICENSE`). The components below are used by this iOS
repository under their own licenses. Where a component is vendored
into this repository, its full license text is kept alongside its
source.

## Soar — DNS-tunnel client library (vendored fork)

- Location: `third_party/soar/`
- Source: https://github.com/getlantern/soar
- Version: based on v0.2.6 (`core/go.mod` requires
  `github.com/getlantern/soar v0.2.6` and replaces it with the
  vendored copy: `replace github.com/getlantern/soar =>
  ../third_party/soar`)
- License: Apache License 2.0 (`third_party/soar/LICENSE`)

This is a modified fork, kept byte-identical to the copy in the
Android repository ([viahamed/unbar](https://github.com/viahamed/unbar)).
`tools/sync_core.py` plus the committed `tools/core-manifest.sha256`
manifest guard against drift between the two copies.

## Psiphon — tunnel-core client library

- Location: Go module dependency
  `github.com/Psiphon-Labs/psiphon-tunnel-core` (see `core/go.mod`),
  plus the vendored patched DTLS fork it pins at
  `third_party/psiphon-dtls/`
- Source: https://github.com/Psiphon-Labs/psiphon-tunnel-core
- License: GNU General Public License v3.0 (GPL-3.0)

Psiphon runs inside the Unbar tunnel and is off by default. Unbar's
own code and Psiphon are both GPL-3.0; Soar above remains
Apache-2.0.

### Bundled range data (inside the Soar fork)

- Location: `third_party/soar/data/`
- License: MIT, Copyright (c) 2026 Kevin Haji
  (full notice in `third_party/soar/data/THIRD_PARTY.md`)

## Go module dependencies (not vendored)

Fetched by the Go toolchain at build time, pinned in `core/go.mod` /
`core/go.sum`:

- **golang.org/x/mobile** (gomobile/gobind — builds the Go core as
  `UnbarCore.xcframework`) — BSD-3-Clause
- **golang.org/x/crypto** — BSD-3-Clause
- **golang.org/x/sys**, **golang.org/x/sync**, **golang.org/x/mod**,
  **golang.org/x/tools** — BSD-3-Clause (indirect/tool dependencies)

## Iran geo bypass data (downloaded, not bundled)

- Not bundled: the app downloads the lists into its private storage
  after the first connect, and refreshes them when they are a day old
  or when the user taps "Update geo files" (`core/geofiles.go`)
- Source: https://github.com/FDeghy/Iran-v2ray-rules (release branch,
  `clash/ipcidr/ir.txt` and `ir.txt`)
- License: GNU General Public License v3.0

## Fonts

No font files are bundled in this repository. The app uses the iOS
system fonts for both English and Persian text.
