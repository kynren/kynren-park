# Links into the app

The app shares `https://app-park.kynren.com/l/<page>` links (`lib/core/app_link.dart`). The admin site serves `/l/*` (a
"get the app" page) and the two files under `/.well-known`.

**Already in place (works by patch and server deploy):** the links in shared messages, the `/l` page, the routes.

**In the code, waiting for a new store release** (native, so a patch cannot carry it): the intent filters in
`AndroidManifest.xml`, `ios/Runner/Runner.entitlements` (`applinks:app-park.kynren.com`) with the `kynren` scheme in
`Info.plist`, and the step in `.github/workflows/ios-build.yml` that puts the entitlements into the unsigned archive.
The Android signing fingerprints are in `docker-compose.vps.yml`. The same release carries full screen brightness for
ticket codes (`screen_brightness`).

**When releasing:**

- If Apple's signing step refuses the entitlement, switch on **Associated Domains** for `com.kynren.storiedlands` under
  Identifiers in the Apple Developer account, and run it again.
- Until testers have the new version, patches to 1.0.1+61 cannot be made from this code (its native side differs).
- Once the new version is out, set `APP_LINKS_LIVE=true` in the server's `.env` (the page's "open it" button), and
  `PLAY_STORE_URL` / `APP_STORE_URL` once the app is public.
