# loop-linux-build-cache

Exact copies of the third-party downloads [loop-linux-build](https://github.com/dabear/loop-linux-build) pins, so its
builds still work if an upstream release disappears. The files are attached to releases of this repository, one
release per set of pins: `pins-<date>`, the date the pins were verified in loop-linux-build's
[docs/VERSIONS.md](https://github.com/dabear/loop-linux-build/blob/main/docs/VERSIONS.md).

**No Apple software is, or ever will be, in this repository**: no Xcode, no iOS SDK, no simulator runtime, nothing from
Apple's downloads. Their license does not allow passing them on.

## How loop-linux-build uses it

loop-linux-build downloads each file from its upstream URL first. Only when that download fails (not when its checksum
is wrong) does it try the same file from the release here:
`https://github.com/dabear/loop-linux-build-cache/releases/download/<tag>/<file>`. Either way the file must match the
SHA-256 pinned in loop-linux-build (`fetch-sim.sh`, `setup-linux.sh`, listed in its `docs/VERSIONS.md`); a file that
does not is refused. The build says which source it used. `LOOP_LINUX_MIRROR=<base URL>` uses another mirror,
`LOOP_LINUX_MIRROR=off` none.

## The files (release `pins-2026-12-17`)

| File | Version | Upstream URL | License | SHA-256 |
|---|---|---|---|---|
| `x86sim-0.17.0-x86_64.AppImage` | x86Sim v0.17.0 | <https://github.com/x86sim/x86sim/releases/download/v0.17.0/x86sim-0.17.0-x86_64.AppImage> | GPL-3.0 | `062efce75951d68cb22ee7e0d739a4c9eddebea075787af0a09dfaccdeb56ee2` |
| `arm64sim-0.16.0.5-aarch64.AppImage` | Arm64Sim v0.16.0.5 | <https://github.com/arm64sim/arm64sim/releases/download/v0.16.0.5/arm64sim-0.16.0.5-aarch64.AppImage> | GPL-3.0 | `0e6e8ce8f8e141a57132dab63714ca6301a76264f50aed6ddd45e4b13c42d295` |
| `swift-6.4.3-RELEASE-ubuntu26.04.tar.gz` | Swift 6.4.3, Ubuntu 26.04 x86-64 | <https://download.swift.org/swift-6.4.3-release/ubuntu2604/swift-6.4.3-RELEASE/swift-6.4.3-RELEASE-ubuntu26.04.tar.gz> | Apache-2.0 with the Runtime Library Exception | `0e408a922a6f00955cbc61ef7a1c40cee3bdbbecb7d50b98ad9aa3b943045613` |
| `swift-6.4.3-RELEASE-ubuntu26.04-aarch64.tar.gz` | Swift 6.4.3, Ubuntu 26.04 arm64 | <https://download.swift.org/swift-6.4.3-release/ubuntu2604-aarch64/swift-6.4.3-RELEASE/swift-6.4.3-RELEASE-ubuntu26.04-aarch64.tar.gz> | Apache-2.0 with the Runtime Library Exception | `5113532a8a9a915fb492c070270ae56eec9e2519f25f94e4742514320a8276b4` |
| `swift-6.4.3-RELEASE-ubi9-aarch64.tar.gz` | Swift 6.4.3, UBI 9 (Fedora) arm64 | <https://download.swift.org/swift-6.4.3-release/ubi9-aarch64/swift-6.4.3-RELEASE/swift-6.4.3-RELEASE-ubi9-aarch64.tar.gz> | Apache-2.0 with the Runtime Library Exception | `49b07ec01f262f6f981cb8efd24dfa2fdb972746cdfa4edb8ebd9d4e4ec4b780` |

The same list, as the workflow reads it: [pins.txt](pins.txt). Each file is under 2 GiB (the limit for a release
asset). Sizes are in the release notes.

**Source of the GPL-3.0 AppImages.** Next to each AppImage the release has its corresponding source, made from the
exact upstream tag with all submodules (recursive), without the `.git` folders: `x86sim-0.17.0-source.tar.gz` (tag
`v0.17.0` of <https://github.com/x86sim/x86sim>) and `arm64sim-0.16.0.5-source.tar.gz` (tag `v0.16.0.5` of
<https://github.com/arm64sim/arm64sim>). `SOURCE-COMMITS.txt` inside lists the commits; the release notes give each
tarball's SHA-256. One of 2 GiB or more is attached in parts (`cat NAME.part-* > NAME`).

## Licenses

The files here are other projects' work, passed on unchanged under their licenses:

- [LICENSES/GPL-3.0.txt](LICENSES/GPL-3.0.txt): x86Sim and Arm64Sim (and Darling, which they include).
- [LICENSES/Apache-2.0-Swift.txt](LICENSES/Apache-2.0-Swift.txt): Swift's license, Apache-2.0 with the Runtime
  Library Exception (`LICENSE.txt` of swiftlang/swift at `swift-6.4.3-RELEASE`), and
  [LICENSES/Swift-NOTICE.txt](LICENSES/Swift-NOTICE.txt), the NOTICE of the Swift toolchain's package manager
  (swiftlang/swift-package-manager at `swift-6.4.3-RELEASE`). Each toolchain archive also carries the license files of
  the components inside it.

## Updating

1. Change the pin in loop-linux-build first (its `docs/VERSIONS.md`, "Updating a pin").
2. Put the same name, URL and SHA-256 in `pins.txt`.
3. **Actions** > **Mirror the pinned downloads** > **Run workflow**, with the tag `pins-<date of the new pins>`.
   It downloads each file, checks it against `pins.txt` (a mismatch stops the run and attaches nothing), and attaches
   it; files already in that release are skipped. Older releases stay, for older versions of loop-linux-build.
4. Set the new tag as loop-linux-build's mirror default.
