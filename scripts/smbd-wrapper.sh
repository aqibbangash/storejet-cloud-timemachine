#!/bin/sh
# Time Machine enablement wrapper for smbd (installed into the firmware rootfs).
#
# On each smbd start it injects an SMB Time Machine share + an Avahi
# advertisement into the live (writable) /etc, then execs the real smbd.
#
# DESIGN NOTE: this MUST be defensive. Nothing here may prevent smbd from
# starting, or you lose all file sharing. Every step is best-effort and the
# final `exec` always runs.
#
# The build pipeline renames the original /usr/sbin/smbd to smbd.real and drops
# this script in its place.

REAL=/usr/sbin/smbd.real
SMBCONF=/etc/samba/smb.conf
AVAHI_DIR=/etc/avahi/services
TMDIR=/home/TimeMachine

{
  # 1) Time Machine share (idempotent)
  if [ -w "$SMBCONF" ] && ! grep -q '^\[TimeMachine\]' "$SMBCONF" 2>/dev/null; then
    mkdir -p "$TMDIR" 2>/dev/null
    chmod 0777 "$TMDIR" 2>/dev/null
    cat >> "$SMBCONF" <<'CONF'

[TimeMachine]
   comment = Time Machine
   path = /home/TimeMachine
   browseable = yes
   read only = no
   guest ok = no
   vfs objects = catia fruit streams_xattr
   fruit:time machine = yes
   fruit:metadata = stream
   fruit:resource = file
   fruit:locking = none
   fruit:encoding = native
   fruit:nfs_aces = no
   fruit:veto_appledouble = no
CONF
  fi

  # 2) Avahi advertisement for SMB Time Machine (avahi auto-reloads this dir)
  if [ -d "$AVAHI_DIR" ] && [ ! -f "$AVAHI_DIR/smb-timemachine.service" ]; then
    cat > "$AVAHI_DIR/smb-timemachine.service" <<'SVC'
<?xml version="1.0" standalone='no'?>
<!DOCTYPE service-group SYSTEM "avahi-service.dtd">
<service-group>
  <name replace-wildcards="yes">%h</name>
  <service>
    <type>_smb._tcp</type>
    <port>445</port>
  </service>
  <service>
    <type>_device-info._tcp</type>
    <port>0</port>
    <txt-record>model=TimeCapsule8,119</txt-record>
  </service>
  <service>
    <type>_adisk._tcp</type>
    <port>9</port>
    <txt-record>dk0=adVN=TimeMachine,adVF=0x82</txt-record>
    <txt-record>sys=waMA=0,adVF=0x100</txt-record>
  </service>
</service-group>
SVC
  fi

  # 3) Retire the AFP-based _adisk so macOS does not see a dead AFP TM target
  if [ -f "$AVAHI_DIR/afp.service" ]; then
    mv "$AVAHI_DIR/afp.service" "$AVAHI_DIR/afp.service.disabled" 2>/dev/null
  fi
} 2>/dev/null || true

exec "$REAL" "$@"
