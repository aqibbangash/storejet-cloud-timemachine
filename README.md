# StoreJet Cloud → Time Machine over SMB

Custom-firmware tooling that adds **SMB Time Machine** support to the **Transcend
StoreJet Cloud 110N / 210N** NAS, so it works as a macOS Time Machine destination
on **macOS 14 (Sonoma) and later** — where Apple removed AFP.

> ⚠️ **End-of-life device, unofficial firmware modification, real brick risk.**
> Read the whole README and [docs/sign-and-flash.md](docs/sign-and-flash.md) first.
> No warranty. You flash at your own risk.

---

## The problem

The StoreJet Cloud (Realtek RTD1195, firmware ≤ 3.9.4) only offers Time Machine
over **AFP** (Netatalk). Apple dropped AFP Time Machine in **macOS 14** and removed
the AFP client entirely afterward. So a perfectly good NAS simply **stops appearing
as a Time Machine disk** on modern Macs — and the product is EOL, so there is no
vendor fix.

Modern macOS does Time Machine over **SMB**, which requires Samba's `vfs_fruit`
module with `fruit:time machine = yes`. The device already **ships** `fruit.so`
(Samba 4.6.16) — it's just never wired up. This project wires it up.

## What it does

It produces a modified firmware image whose root filesystem wraps `/usr/sbin/smbd`
with a small boot script ([`scripts/smbd-wrapper.sh`](scripts/smbd-wrapper.sh)) that,
on each start:

1. adds a `[TimeMachine]` `vfs_fruit` share to `smb.conf`,
2. publishes an Avahi `_adisk._tcp` Time Machine advertisement over **SMB**,
3. retires the dead AFP `_adisk` advertisement,

then `exec`s the real `smbd`. **Nothing else is touched** — kernel, bootloader,
`/etc`, and the rescue partition are all left stock. The backup target is the
`TimeMachine` SMB share, backed by `/home/TimeMachine` on the data disk.

## Why it's even possible to flash

- The flasher (`/usr/sbin/nas-upgrade`, a readable shell script) has **secure boot
  off** (`secure_boot=0`) and its RSA-signature path **commented out**. The only
  active integrity check is a Realtek `RtSSL` digest signed with **AES-128-ECB,
  key `0`** — a *fixed, public* key, i.e. an obfuscated checksum, not a signature.
  You regenerate it on-device after patching, so a modified image passes.
- The firmware image is a plain **tar** of flashing tools + partition images; the
  rootfs is a standard **Squashfs 4.0 / XZ** filesystem.

## Compatibility

Built and verified on:

| | |
|---|---|
| Model | **Transcend StoreJet Cloud 210N** (`TS-SJC210N`) |
| SoC | Realtek **RTD1195** (`armv7l` / armhf) |
| Firmware | **3.9.4** (build 20210326) |
| Userland | Debian 7, Samba **4.6.16** (with `vfs_fruit`) |

The **110N** is the same platform (image without the `_N` suffix). Other firmware
versions or models may differ — **read the scripts before running them**, and check
your rootfs partition size with `cat /proc/mtd` (the line named `/`).

## Requirements

- **Docker** — the unpack/repack runs in a Debian container *as root* to preserve
  Linux ownership / `setuid` / xattrs. (Doing this on macOS as a normal user
  silently corrupts the rootfs — don't.)
- `bash`, `curl`, `tar`
- **SSH** access to the NAS as `admin` (the device runs `sshd` on port 22)
- The NAS **web admin panel** (for the manual firmware upload)

## Quick start

```bash
# 1. Download STOCK firmware for your model from Transcend's S3 (NOT shipped here)
MODEL=210N ./scripts/fetch-firmware.sh firmware

# 2. Build a recovery image FIRST (pristine stock, version-bumped), then sign+keep it
RECOVERY=1 NEWVER=3.9.6 ./scripts/patch-firmware.sh firmware/install_v3.9_N.img install_RECOVERY.img

# 3. Build the Time Machine image
NEWVER=3.9.5 ./scripts/patch-firmware.sh firmware/install_v3.9_N.img install_TM.img

# 4. Sign on the device with RtSSL, then flash via the web UI
#    -> follow docs/sign-and-flash.md
```

`NEWVER` must be **higher than the version currently installed** on your NAS or the
web UI rejects the upload (it only allows "newer" images). It does not change the
reported firmware version after flashing (we leave `/etc` untouched on purpose).

## How it works (deep dive)

1. **Locate firmware.** The updater (`/usr/lib/python2.7/site-packages/nas/firmware.py`)
   downloads from an S3 bucket: `https://s3-ap-northeast-1.amazonaws.com/fw.storejetcloud.com/`.
   The image name is `install_v<major><_N>.img` (`_N` for `*10N` models).
2. **Image format.** A GNU tar containing flashing tools (`install_a`, `nandwrite`,
   `ubiformat`, `flash_erase`) + `config.txt` + `omv/*` partition images. The root
   filesystem is `omv/squashfs1.img` (mtd `/`, 160 MiB on the 210N); `/etc` is the
   separate `omv/ubifs_etc.img` (we don't touch it).
3. **Patch.** Unpack the rootfs squashfs *as root*, rename `smbd → smbd.real`, drop
   in the wrapper, repack with **plain XZ, 128 KiB block — no BCJ filter** (the
   stock image uses no filter; an unsupported filter would stop the kernel from
   mounting the rootfs). Must fit the partition (verify `cat /proc/mtd`).
4. **Re-tar** in the original member order.
5. **Bump `config.txt` version** to pass the upload gate.
6. **Re-sign on device** with `RtSSL ... -aes_128_ecb -k 0`.
7. **Flash** via the web panel's manual firmware upload.

## Safety & recovery

See [docs/sign-and-flash.md](docs/sign-and-flash.md). In short: keep the recovery
image, and know that a non-booting device is recovered via the **UART serial
console** (`ttyS0 @ 115200`, `bootdelay=0`) + U-Boot — i.e. opening the case with a
USB-TTL adapter. Don't flash unless you're willing to do that if it goes wrong.

## Legal / disclaimer

This is an **interoperability and repair** project for hardware you own. It does
**not** redistribute any Transcend firmware or binaries — the scripts download the
stock image from Transcend's own servers, and patch it locally on your machine.

Transcend, StoreJet, Realtek, Time Machine and macOS are trademarks of their
respective owners. This project is **not affiliated with, authorized, or endorsed
by** Transcend Information, Inc. or Apple Inc. Provided "as is", without warranty of
any kind. See [LICENSE](LICENSE).

## License

[MIT](LICENSE)
