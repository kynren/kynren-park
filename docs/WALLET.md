# Tickets in Apple Wallet and Google Wallet

The app can offer "Add to Apple Wallet" (iPhone) and "Add to Google Wallet" (Android) on a booked ticket. Each one stays
**hidden until the park's own signing accounts are on the server**: nothing is faked. The staff console shows which are
on under App Settings → Guest experience → Tickets in phone wallets.

How it works: the app asks the API for the pass. The API finds the ticket in that guest's own linked bookings, so a guest
can only add their own tickets. Then:

- **Google Wallet:** the API returns a signed "Save to Google Wallet" link.
- **Apple Wallet:** the API returns a link that works for 5 minutes and downloads a signed `.pkpass` file.

The pass holds the same QR the gate scans. Code: `apps/api/src/wallet/`.

## Apple Wallet

Needs the Apple Developer account (the one that publishes the iPhone app):

1. In Certificates, Identifiers & Profiles → Identifiers, add a **Pass Type ID**, e.g. `pass.com.kynren.tickets`.
2. Create a certificate for it (Certificates → +, "Pass Type ID Certificate"). Download it and export the certificate and its private key as PEM files.
3. Download Apple's **WWDR intermediate certificate** (G4) and convert it to PEM.
4. Put these in the server's `/srv/kynren-park/.env`, as the base64 of each PEM file. Never put them in the repo or in chat:

   ```
   APPLE_PASS_TYPE_ID=pass.com.kynren.tickets
   APPLE_TEAM_ID=<the 10-character team id>
   APPLE_PASS_CERT=<base64 of the certificate PEM>
   APPLE_PASS_KEY=<base64 of the private key PEM>
   APPLE_PASS_KEY_PASSPHRASE=<only if the key has one>
   APPLE_WWDR_CERT=<base64 of the WWDR PEM>
   ```

## Google Wallet

1. In the Google Pay & Wallet Console, create an **issuer account** and request publishing access for Event tickets.
2. In Google Cloud, enable the Google Wallet API, create a **service account**, give it access in the Wallet Console, and download its JSON key.
3. Put these in the server's `.env`:

   ```
   GOOGLE_WALLET_ISSUER_ID=<the issuer id, digits>
   GOOGLE_WALLET_SERVICE_ACCOUNT=<the service account's email>
   GOOGLE_WALLET_PRIVATE_KEY=<base64 of the private_key field from the JSON key>
   ```

The pass design (the event class) travels inside each signed link. Google reviews it before passes go live
to everyone; until then, only test accounts added in the console can save them.

## Switching it on

After adding the settings, restart the API (`docker compose -f docker-compose.vps.yml up -d --no-deps api`). Then check
`https://app-park.kynren.com/api/wallet/status`: it should say `true` for the wallet you set up. The app shows the button
the next time a guest opens a ticket.
