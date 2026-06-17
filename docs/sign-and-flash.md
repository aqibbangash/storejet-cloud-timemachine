# Signing and flashing

After `patch-firmware.sh` you have an **unsigned** image (e.g. `install_TM.img`).
The device's flasher validates a Realtek `RtSSL` checksum, so you must re-sign on
the device, then flash through the web admin panel.

Throughout, replace `NAS_IP` with your device's address and `admin` with your
admin account.

---

## 1. Copy the unsigned image onto the NAS

Any path inside one of your shares works (e.g. your home share over SMB), or scp:

```bash
scp -O install_TM.img admin@NAS_IP:/home/admin/install_TM.img
```

> Older OpenSSH on the device may need legacy options, e.g.:
> `ssh -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa admin@NAS_IP`

---

## 2. Sign it on the device with RtSSL

SSH in as `admin` and run:

```sh
cd /home/admin
# Append the Realtek integrity checksum (AES-128-ECB, key 0 — a fixed key):
RtSSL dgst -mars_sha1 -a -i install_TM.img -sign -aes_128_ecb -k 0
# Verify — must print: hash value of 'install_TM.img' is correct
RtSSL dgst -mars_sha1 -c -i install_TM.img -sign -aes_128_ecb -k 0
```

If verify says **correct**, the flasher (`/usr/sbin/nas-upgrade`) will accept it.

---

## 3. Flash via the web admin panel

The actual flash needs the root web backend, so it is done from the browser, not SSH.

1. Open `http://NAS_IP`, log in as `admin`.
2. **Settings / Preferences → Firmware**.
3. Click **Browse** — a file tree opens that only lists `.img` files.
4. Navigate into the share where you put the image and select **`install_TM.img`**.
5. Confirm the upgrade. It checks the version (your `NEWVER` must be higher than the
   installed version) and the `RtSSL` checksum, then **reboots into flash mode**.
6. **Wait ~5 minutes. Do NOT power off** while the update LED blinks. It reboots
   into the patched firmware on its own. (SSH/SMB drop during this — expected.)

---

## 4. Add the Time Machine destination (on the Mac)

**System Settings → General → Time Machine → Add Backup Disk** → pick your NAS
(advertised by its hostname) → enter the NAS login → start the first backup.

Verify server-side (optional):

```sh
# On the NAS:
testparm -s | sed -n '/\[TimeMachine\]/,/^$/p'   # share present, fruit:time machine = yes
ls -ld /home/TimeMachine
# On the Mac:
dns-sd -Z _adisk._tcp local.                     # _adisk TXT shows dk0=adVN=TimeMachine,adVF=0x82
```

---

## Safety & recovery

**Always build a recovery image first** (pristine stock, version-bumped so it can
be re-flashed even though the reported version stays the same):

```bash
RECOVERY=1 NEWVER=3.9.6 ./scripts/patch-firmware.sh firmware/install_v3.9_N.img install_RECOVERY.img
# sign it on the device exactly like step 2, keep it on the NAS
```

- **Boots but misbehaves:** flash `install_RECOVERY.img` via the web panel → back to stock.
- **Does not boot:** the web panel is unreachable; recover via the **serial console**.
  Realtek RTD1195 boards expose a UART header (`ttyS0 @ 115200 8N1`, `bootdelay=0`).
  A ~$5 USB‑TTL adapter + interrupting U‑Boot lets you reflash. This is the only
  path that needs to open the case, and the only thing standing between you and a
  brick — so don't flash without being willing to do it if needed.

**No warranty.** This modifies an end-of-life device's firmware. You accept the risk.
