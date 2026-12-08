# Links into the app

The app shares `https://app-park.kynren.com/l/<page>` links (`lib/core/app_link.dart`). The admin site serves `/l/*` (a
"get the app" page) and the two files under `/.well-known`.

**Already in place (works by patch and server deploy):** the links in shared messages, the `/l` page, the routes.

**Still needed for a tap to open the app itself — these are native, so they go in a new store release, not a patch.**
Make these changes only when building that release: until it is out they would stop patches being accepted.

1. `android/app/src/main/AndroidManifest.xml`, inside the `.MainActivity` activity:

```xml
<intent-filter android:autoVerify="true">
    <action android:name="android.intent.action.VIEW"/>
    <category android:name="android.intent.category.DEFAULT"/>
    <category android:name="android.intent.category.BROWSABLE"/>
    <data android:scheme="https" android:host="app-park.kynren.com" android:pathPrefix="/l"/>
</intent-filter>
<intent-filter>
    <action android:name="android.intent.action.VIEW"/>
    <category android:name="android.intent.category.DEFAULT"/>
    <category android:name="android.intent.category.BROWSABLE"/>
    <data android:scheme="kynren"/>
</intent-filter>
```

2. iOS: new `ios/Runner/Runner.entitlements` with `com.apple.developer.associated-domains` =
   `applinks:app-park.kynren.com`, set as `CODE_SIGN_ENTITLEMENTS` on the Runner target, with the Associated Domains
   capability on the App ID; and in `Info.plist` a `CFBundleURLTypes` entry for the scheme `kynren`.
   (If the push entitlement is added by then, keep both in the same file.)

3. Server `.env`: `ANDROID_CERT_SHA256` (Play Console → App integrity → app signing key), `PLAY_STORE_URL`,
   `APP_STORE_URL` once published, and `APP_LINKS_LIVE=true` once the new release is out.
