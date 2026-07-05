# X4: Foundations — CrossOver MoltenVK Fix (macOS)

Make **X4: Foundations** launch under **CrossOver** on macOS when it dies with:

> **Couldn't select a compatible vulkan device from (default 1)**

One command downloads the correct Vulkan driver, patches an isolated copy of
CrossOver, and leaves your original installation untouched.

Verified on Apple Silicon (M4 Pro) with CrossOver 26.2 and MoltenVK v1.4.1.

---

## Why X4 fails

X4's engine requires the Vulkan feature `VkPhysicalDeviceFeatures.logicOp`.
MoltenVK (the Vulkan-on-Metal layer) only advertises `logicOp` when it is
compiled with **`MVK_USE_METAL_PRIVATE_API=1`**. The MoltenVK that CrossOver
bundles is **not** built that way, so it reports no compatible device and X4
refuses to start.

The fix is to replace CrossOver's `libMoltenVK.dylib` with the official
KhronosGroup **private-API** build (`MoltenVK-macos-privateapi.tar`). Because
editing a file inside the bundle breaks its code signature, the script also
strips the download's quarantine flag from the whole app (**including
symlinks** — the tricky part) and re-signs the bundle ad-hoc so Gatekeeper
stops calling it "damaged".

---

## Requirements

- macOS (Apple Silicon or Intel — the driver is a universal binary)
- CrossOver installed at `/Applications/CrossOver.app`
- Xcode Command Line Tools (`xcode-select --install`) — provides `codesign`,
  `xattr`, etc. (usually already present)
- No `sudo` needed. The patched copy lands in `~/Applications`.

---

## Quick start

**Option A — run it directly (recommended):**

```bash
curl -fsSL https://raw.githubusercontent.com/icetear/x4-crossover-moltenvk-fix/main/apply-x4-moltenvk-fix.sh | bash
```

**Option B — clone and inspect first (do this if you like to read what you run):**

```bash
git clone https://github.com/icetear/x4-crossover-moltenvk-fix.git
cd x4-crossover-moltenvk-fix
./apply-x4-moltenvk-fix.sh
```

When it finishes:

```bash
open ~/Applications/CrossOver.app
```

…then start **X4: Foundations** from inside that CrossOver window as usual.

> **Always launch X4 from the copy in `~/Applications`**, not from the original
> in `/Applications` (which is intentionally left unmodified).

---

## What the script does

1. **Preflight** — confirms macOS, CrossOver, and required tools are present.
2. **Download** the official `MoltenVK-macos-privateapi.tar` (v1.4.1) and
   extract `libMoltenVK.dylib`.
3. **Copy** `/Applications/CrossOver.app` → `~/Applications/CrossOver.app`
   with `ditto` (the original stays pristine).
4. **Swap** the bundled driver for the private-API build, keeping a per-copy
   backup at `…/libMoltenVK.dylib.crossover-orig`.
5. **Ad-hoc sign** the new dylib.
6. **Strip quarantine** recursively, symlink-aware
   (`xattr -r -s -d com.apple.quarantine`).
7. **Re-sign** the whole bundle ad-hoc
   (`codesign --force --deep --preserve-metadata=entitlements -s -`).

---

## Options

All configuration is via environment variables:

| Variable      | Default                                            | Purpose                                                        |
|---------------|----------------------------------------------------|----------------------------------------------------------------|
| `FORCE`       | `0`                                                | `1` = overwrite an existing patched copy instead of backing it up |
| `MVK_VERSION` | `v1.4.1`                                            | MoltenVK release tag to download                               |
| `MVK_URL`     | derived from `MVK_VERSION`                          | Full download URL override                                     |
| `MVK_LOCAL`   | *(empty)*                                           | Use a local `MoltenVK-macos-privateapi.tar` **or** a bare `libMoltenVK.dylib` instead of downloading |
| `SRC_APP`     | `/Applications/CrossOver.app`                       | Source CrossOver bundle                                        |
| `DEST_APP`    | `~/Applications/CrossOver.app`                      | Where the patched copy goes                                    |

Examples:

```bash
# Overwrite the previous copy in place
FORCE=1 ./apply-x4-moltenvk-fix.sh

# Patch from an already-downloaded archive (no network)
MVK_LOCAL=~/Downloads/MoltenVK-macos-privateapi.tar ./apply-x4-moltenvk-fix.sh
```

---

## After a CrossOver update

CrossOver updates replace the app in `/Applications` and revert the driver.
Just run the script again — it re-copies and re-patches from scratch:

```bash
./apply-x4-moltenvk-fix.sh
```

---

## Uninstall

The original CrossOver was never modified, so undoing the fix just means
deleting the patched copy:

```bash
./uninstall-x4-moltenvk-fix.sh
# or simply:
rm -rf ~/Applications/CrossOver.app
```

---

## Troubleshooting

- **"CrossOver.app is damaged and can't be opened."** Re-run the script; the
  quarantine strip + ad-hoc re-sign is exactly what clears this. If it
  persists, remove the copy and run with `FORCE=1`.
- **Still "Couldn't select a compatible vulkan device".** Make sure you are
  launching the copy in `~/Applications`, not `/Applications`. Confirm the
  driver was replaced: the patched `libMoltenVK.dylib` is noticeably larger
  than the stock one.
- **Download blocked / offline.** Grab
  [`MoltenVK-macos-privateapi.tar`](https://github.com/KhronosGroup/MoltenVK/releases/tag/v1.4.1)
  manually and pass it via `MVK_LOCAL=...`.

---

## Credits & disclaimer

- MoltenVK © KhronosGroup — <https://github.com/KhronosGroup/MoltenVK>
- Root cause discussion:
  [MoltenVK #2094](https://github.com/KhronosGroup/MoltenVK/issues/2094),
  [CodeWeavers X4 forum](https://www.codeweavers.com/compatibility/crossover/forum/x4-foundations)

This is an unofficial community fix. It is **not** affiliated with or endorsed
by Egosoft, CodeWeavers, or KhronosGroup. Ad-hoc signing uses Apple's private
Metal API build of MoltenVK, which is unsuitable for App Store distribution but
perfectly fine for running your own games. Use at your own risk.

MIT licensed — see [LICENSE](LICENSE).
