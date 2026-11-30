#!/usr/bin/env bash
#
# Nightly encrypted backup of the whole park database (guest accounts, bookings, the ticket-buyer mirror, content).
# Installed on the server as /home/kynren/backup-park-db.sh (see docs/BACKUPS.md), run by the kynren user's cron:
#
#   45 2 * * * /home/kynren/backup-park-db.sh >> /home/kynren/backup-park-db.log 2>&1
#
# The dump is encrypted to a PUBLIC key as it is written, so the plain database never touches the disk and a copy of the
# file is useless without the private key, which is NOT kept on this server. BACKUP_GPG_RECIPIENT (the key's fingerprint)
# is read from /etc/kynren/backup.env. Files are pruned after 14 days by /home/kynren/prune-old-backups.sh.
#
# After every run it writes a small status file (file names, sizes and times only: nothing from the database) that the
# API reads, read-only, to show the backups in the staff console (System -> Backups -> Full database backups).
#
# To restore: deploy/restore-park-db.sh, on a machine that holds the private key (docs/BACKUPS.md).

set -euo pipefail
umask 077
cd /

BACKUP_DIR="${BACKUP_DIR:-/srv/backups}"
STATUS_DIR="${STATUS_DIR:-/home/kynren/park-backup-status}"
KEEP_DAYS="${KEEP_DAYS:-14}"
PG_CONTAINER="${PG_CONTAINER:-kynren-park-postgres}"
PG_USER="${PG_USER:-kynren_park}"
PG_DB="${PG_DB:-kynren_park}"
CONF="${BACKUP_CONF:-/etc/kynren/backup.env}"
[ -f "$CONF" ] && . "$CONF"

iso() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }

# status.json: { updatedAt, keepDays, encrypted, offsite, lastRun: { ok, at, message }, backups: [{ name, size, takenAt }] }
write_status() {
  local ok="$1" message="${2//[\"\\]/}" tmp first=1 f
  mkdir -p "$STATUS_DIR"
  chmod 755 "$STATUS_DIR"
  tmp="$STATUS_DIR/.status.$$"
  {
    printf '{"updatedAt":"%s","keepDays":%s,"encrypted":true,"offsite":false,' "$(iso "$(date +%s)")" "$KEEP_DAYS"
    printf '"lastRun":{"ok":%s,"at":"%s","message":"%s"},"backups":[' "$ok" "$(iso "$(date +%s)")" "$message"
    for f in "$BACKUP_DIR"/kynren-park-nightly-*.dump.gpg; do
      [ -e "$f" ] || continue
      [ "$first" = 1 ] || printf ','
      first=0
      printf '{"name":"%s","size":%s,"takenAt":"%s"}' "$(basename "$f")" "$(stat -c %s "$f")" "$(iso "$(stat -c %Y "$f")")"
    done
    printf ']}\n'
  } > "$tmp"
  chmod 644 "$tmp"
  mv "$tmp" "$STATUS_DIR/status.json"
}

if [ "${1:-}" = "--status-only" ]; then
  write_status true "status refreshed"
  exit 0
fi

out=""
fail() {
  [ -n "$out" ] && rm -f "$out.part"
  echo "$(date -Is) park backup FAILED: $1" >&2
  write_status false "$1" || true
  exit 1
}
trap 'fail "the backup command stopped with an error (line $LINENO)"' ERR

[ -n "${BACKUP_GPG_RECIPIENT:-}" ] || fail "BACKUP_GPG_RECIPIENT is not set (see $CONF)"

stamp="$(date +%Y%m%d-%H%M%S)"
out="$BACKUP_DIR/kynren-park-nightly-$stamp.dump.gpg"

# pipefail: a failed pg_dump fails the whole pipeline instead of leaving a tiny "backup" behind
docker exec "$PG_CONTAINER" pg_dump -U "$PG_USER" -d "$PG_DB" -Fc \
  | gpg --batch --yes --trust-model always --encrypt --recipient "$BACKUP_GPG_RECIPIENT" --output "$out.part"

size="$(stat -c %s "$out.part")"
[ "$size" -ge 1000000 ] || fail "only $size bytes were written"
mv "$out.part" "$out"
trap - ERR
echo "$(date -Is) park backup ok: $out ($size bytes)"
write_status true "ok"
