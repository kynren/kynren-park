# Backups and restore

There are two layers. Use the first for everyday mistakes and the second for a disaster.

| | Content snapshots | Full database backups |
|---|---|---|
| What | The park's content: attractions, weekly programme, map and pins, facility categories, food, shops, ticket types, home screen, branding, app images, info pages, walkthrough, notification templates | Everything, guest data included |
| Not included | Guest data (accounts, plans, favourites, orders, tickets, linked orders), staff accounts and permissions, the day's live show sessions, announcements, the Smeetz copy | — |
| When | Before staff change anything (at most every 15 min), every night after 02:00, before every restore, and whenever staff press "Take snapshot now" | Every night at 02:45 |
| Kept | Automatic: all for 7 days, then one a day to 60 days. Taken by staff: until deleted | 14 days |
| Where | In the database (`ContentSnapshot`), so they are also inside every full backup | `/srv/backups` on the server, encrypted to a key that is not on the server |
| Restore | Staff console, System → Backups (admins only), in a few clicks | `deploy/restore-park-db.sh` (below) |

## Content snapshots (staff console)

System → Backups → Content snapshots. Open a snapshot to see what restoring it would change: what it brings back, removes and changes. To restore, press "Restore this snapshot". Only admins can restore.

- **Safety copy.** A copy of the content as it is now is taken first ("Safety copy" in the list). The page also offers "Undo this restore".
- **Guest data.** Guest data is never touched. Anything the restore would remove that guests still use is hidden instead of deleted. That covers an attraction someone favourited or has sessions, a restaurant or dish on an order, and a ticket type someone holds.
- **All or nothing.** The restore runs in one transaction: if anything fails, nothing changes.
- **Download and upload.** You can download a snapshot as a file, which holds no personal data and can be kept off the server. Admins can upload such a file again, compare it, and restore it.

Code: `apps/api/src/backups/`. What is in a snapshot, and how each table is put back, is in `content-tables.ts`.

## Full database backups (server)

`deploy/backup-park-db.sh` is installed on the server as `/home/kynren/backup-park-db.sh`, run by the `kynren` cron at 02:45:

- It writes `kynren-park-nightly-<time>.dump.gpg` to `/srv/backups`, encrypted as it is written to the public key in `/etc/kynren/backup.env`.
- `/home/kynren/prune-old-backups.sh` deletes copies older than 14 days.
- After each run it writes `/home/kynren/park-backup-status/status.json`. That file holds only file names, sizes and times. The API reads it, read-only, to show the backups in the console and to warn when the newest is over 26 hours old or the last run failed.

**Installing or updating the script** (after `git pull` in `/srv/kynren-park`):

```sh
install -m 700 /srv/kynren-park/deploy/backup-park-db.sh /home/kynren/backup-park-db.sh
/home/kynren/backup-park-db.sh --status-only   # write the status file now, without taking a backup
```

Optional: refresh the list after the 03:30 prune with an extra cron line, `35 3 * * * /home/kynren/backup-park-db.sh --status-only`.

### Restoring a full backup (disaster recovery)

Use this only when the database itself is lost or damaged. It replaces everything, so every guest, booking and content change made since the backup is gone.

You need the backup's **private key**. It is deliberately not on the server. Keep it somewhere safe, with a copy away from the office.

1. On the machine that holds the key, with `ssh kynren-selfhost` working, **rehearse first**:

   ```sh
   deploy/restore-park-db.sh kynren-park-nightly-20261130-024501.dump.gpg
   ```

   It streams the backup through this machine, decrypting it on the way; nothing is written to this machine's disk. It restores the backup into a scratch database on the server and shows its counts (guests, bookings, attractions, pins, newest migration) next to the live database. Then it drops the scratch copy. Nothing live changes.

2. If that looks right, run it again with `--apply` and type `RESTORE`. It stops the API, swaps the restored copy in, and starts the API again. The old live database is **kept**, renamed `kynren_park_before_restore_<time>`. The script prints the commands to undo the swap and to drop the old copy. Drop it within 14 days, because it holds guest data.

3. Check `https://app-park.kynren.com/api/health` and the console. If the backup is older than the newest migration, run `prisma migrate deploy` as in the deploy notes.

The script was tested on the server on 30 Nov 2026 with a throwaway key: rehearsal, `--apply` and the swap. **The real key has never been used to restore.** Run a rehearsal with it once (step 1 changes nothing live) to be sure the key works.

### Known gaps

- The full backups are on the same server and disk as the database. They do not survive the loss of the server. An off-site copy (UK/EEA) still needs a destination and a login: see `docs/privacy/DATA-PROTECTION.md`.
- Pictures are stored in the database (`MediaFile`), so the full backups include them. Content snapshots refer to pictures by address; pictures are never deleted, so a snapshot's pictures stay available.
