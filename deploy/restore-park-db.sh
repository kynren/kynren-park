#!/usr/bin/env bash
#
# Disaster recovery: put a nightly full-database backup back. Read docs/BACKUPS.md first.
#
# Run it on a machine that holds the backup's PRIVATE key (it is not on the server) and can `ssh kynren-selfhost`:
#
#   deploy/restore-park-db.sh kynren-park-nightly-20261130-024501.dump.gpg            # rehearse: restore into a scratch
#                                                                                     # database, compare, then drop it
#   deploy/restore-park-db.sh kynren-park-nightly-20261130-024501.dump.gpg --apply    # make it the live database
#
# The backup is decrypted as it streams through this machine and is never written to its disk. On --apply the live
# database is not deleted: it is renamed to kynren_park_before_restore_<time>, so the restore can be undone (the commands
# are printed at the end). Drop that copy once you are sure, and within 14 days (it holds guest data).
#
# Settings (environment): SSH_HOST (kynren-selfhost; "local" when running on the server itself), BACKUP_DIR (/srv/backups),
# PG_CONTAINER (kynren-park-postgres), PG_USER (kynren_park), LIVE_DB (kynren_park), CHECK_DB (kynren_park_restore_check),
# COMPOSE_DIR (/srv/kynren-park), API_SERVICE (api; "none" to leave the API alone, for tests), GNUPGHOME (gpg's own).

set -euo pipefail

NAME="${1:-}"
APPLY="${2:-}"
SSH_HOST="${SSH_HOST:-kynren-selfhost}"
BACKUP_DIR="${BACKUP_DIR:-/srv/backups}"
PG_CONTAINER="${PG_CONTAINER:-kynren-park-postgres}"
PG_USER="${PG_USER:-kynren_park}"
LIVE_DB="${LIVE_DB:-kynren_park}"
CHECK_DB="${CHECK_DB:-kynren_park_restore_check}"
COMPOSE_DIR="${COMPOSE_DIR:-/srv/kynren-park}"
API_SERVICE="${API_SERVICE:-api}"

die() { echo "restore: $*" >&2; exit 1; }
[[ "$NAME" =~ ^[A-Za-z0-9._-]+\.dump\.gpg$ ]] || die "give the backup's file name, e.g. kynren-park-nightly-20261130-024501.dump.gpg"
[ -z "$APPLY" ] || [ "$APPLY" = "--apply" ] || die "the only option is --apply"
for v in "$PG_USER" "$LIVE_DB" "$CHECK_DB" "$PG_CONTAINER"; do [[ "$v" =~ ^[A-Za-z0-9_-]+$ ]] || die "unexpected name: $v"; done
[ "$LIVE_DB" != "$CHECK_DB" ] || die "LIVE_DB and CHECK_DB must differ"
command -v gpg >/dev/null || die "gpg is not installed here"

# run a command on the server (or here, when SSH_HOST=local)
remote() { if [ "$SSH_HOST" = local ]; then bash -c "$1" </dev/null; else ssh -n "$SSH_HOST" "$1"; fi; } # never eats the keyboard
remote_in() { if [ "$SSH_HOST" = local ]; then bash -c "$1"; else ssh "$SSH_HOST" "$1"; fi; } # reads this script's stdin
psql_on() { remote "docker exec $PG_CONTAINER psql -v ON_ERROR_STOP=1 -U $PG_USER -d $1 -Atc \"$2\""; }

counts() {
  psql_on "$1" "select 'guests', count(*)::text from \\\"User\\\" union all select 'bookings', count(*)::text from \\\"Booking\\\" union all select 'linked orders', count(*)::text from \\\"SmeetzLinkedOrder\\\" union all select 'ticket orders (Smeetz copy)', count(*)::text from \\\"SmeetzOrder\\\" union all select 'attractions', count(*)::text from \\\"Attraction\\\" union all select 'map pins', count(*)::text from \\\"PointOfInterest\\\" union all select 'newest migration', max(migration_name) from \\\"_prisma_migrations\\\"" 2>/dev/null \
    || echo "(no park data)|-"
}

echo "== Checking the backup is on the server"
remote "test -s '$BACKUP_DIR/$NAME'" || die "$BACKUP_DIR/$NAME not found on $SSH_HOST"

echo "== Restoring it into the scratch database $CHECK_DB"
remote "docker exec $PG_CONTAINER dropdb -U $PG_USER --if-exists $CHECK_DB && docker exec $PG_CONTAINER createdb -U $PG_USER $CHECK_DB"
remote "cat '$BACKUP_DIR/$NAME'" \
  | gpg --batch --quiet --decrypt \
  | remote_in "docker exec -i $PG_CONTAINER pg_restore -U $PG_USER -d $CHECK_DB --no-owner --exit-on-error" \
  || { remote "docker exec $PG_CONTAINER dropdb -U $PG_USER --if-exists $CHECK_DB" || true; die "the restore failed; nothing live was changed"; }

echo "== The backup compared with the live database"
printf '  %-30s %-34s %s\n' '' backup live
paste <(counts "$CHECK_DB") <(counts "$LIVE_DB") | awk -F'[|\t]' '{ printf "  %-30s %-34s %s\n", $1, $2, $4 }'

if [ "$APPLY" != "--apply" ]; then
  remote "docker exec $PG_CONTAINER dropdb -U $PG_USER $CHECK_DB"
  echo "== Rehearsal OK: the backup can be restored. The scratch copy has been dropped; nothing live was changed."
  echo "   To make this backup live, run again with --apply."
  exit 0
fi

echo
echo "!! --apply: the live database ($LIVE_DB) will be replaced by this backup. Every change since the backup was taken"
echo "!! (new guests, bookings, linked orders, content edits) will no longer be in the live database."
read -r -p "Type RESTORE to go ahead: " answer
[ "$answer" = "RESTORE" ] || { remote "docker exec $PG_CONTAINER dropdb -U $PG_USER $CHECK_DB" || true; die "stopped; the scratch copy was dropped, nothing live was changed"; }

OLD_DB="${LIVE_DB}_before_restore_$(date +%Y%m%d_%H%M%S)"
if [ "$API_SERVICE" != none ]; then
  echo "== Stopping the API"
  remote "cd $COMPOSE_DIR && docker compose -f docker-compose.vps.yml stop $API_SERVICE"
fi
echo "== Swapping the databases (the live one is kept as $OLD_DB)"
psql_on postgres "select pg_terminate_backend(pid) from pg_stat_activity where datname in ('$LIVE_DB', '$CHECK_DB') and pid <> pg_backend_pid()" >/dev/null
psql_on postgres "alter database \\\"$LIVE_DB\\\" rename to \\\"$OLD_DB\\\""
psql_on postgres "alter database \\\"$CHECK_DB\\\" rename to \\\"$LIVE_DB\\\""
if [ "$API_SERVICE" != none ]; then
  echo "== Starting the API"
  remote "cd $COMPOSE_DIR && docker compose -f docker-compose.vps.yml start $API_SERVICE"
fi

echo
echo "== Done. The live database is now the backup $NAME."
echo "   Check https://app-park.kynren.com/api/health and the staff console."
echo "   To undo, put the previous database back:"
echo "     docker compose -f docker-compose.vps.yml stop api   (in $COMPOSE_DIR)"
echo "     docker exec $PG_CONTAINER psql -U $PG_USER -d postgres -c 'alter database \"$LIVE_DB\" rename to \"${LIVE_DB}_restored_unwanted\"'"
echo "     docker exec $PG_CONTAINER psql -U $PG_USER -d postgres -c 'alter database \"$OLD_DB\" rename to \"$LIVE_DB\"'"
echo "     docker compose -f docker-compose.vps.yml start api"
echo "   When you are sure, drop the old copy (it holds guest data; within 14 days):"
echo "     docker exec $PG_CONTAINER dropdb -U $PG_USER $OLD_DB"
