# Store privacy answers (Apple "App Privacy" and Google Play "Data safety")

Draft for **Kynren – The Storied Lands** as released on 7 December 2026 (1.0.1+61 with patches). These are legal
declarations: whoever owns data protection should check them, and a person enters them. If the app changes what it sends,
change this file first.

## Settle these before filling in the forms

1. **Access needs are health data.** The Accessibility screen saves "wheelchair user", "low vision", "deaf" and "sensory
   sensitivities" to the guest's account. Under UK GDPR that needs explicit consent. Either add that consent, or keep these
   choices on the phone only (a small app change, after which the "Sensitive Info" and "Health info" rows below go).
2. **A web page for deleting an account.** Google asks for a link where someone can request deletion without the app.
3. **A privacy page that mentions the app.** kynren.com/privacy does not yet (text in `docs/privacy/website-app-section.md`).
4. **How long ratings are kept.** No period is set.
5. **Reporting a chat answer.** We read Google's AI-content rule as not covering us (the chat is not a central feature), but
   Apple's guideline 1.2 asks apps with AI-created content for a way to report it. A "Report this answer" link would settle it.

## Apple: App Store Connect → App Privacy

"Do you or your third-party partners collect data from this app?" **Yes.**
"Used to track you" is **No** for everything: no advertising, no advertising identifiers, no data brokers.

| Data type | Linked to the guest? | Purposes | What it is |
|---|---|---|---|
| Contact Info → Email Address | Linked | App Functionality; Developer's Advertising or Marketing | Account, tickets, gifted tickets; marketing only if ticked |
| Contact Info → Name | Linked | App Functionality; Developer's Advertising or Marketing | Account |
| Location → Precise Location | Linked | App Functionality | Position when signed in and allowed; a group's meeting spot |
| Sensitive Info | Linked | App Functionality | Access needs saved to the account (see point 1) |
| Purchases → Purchase History | Linked | App Functionality | Ticket orders |
| Identifiers → User ID | Linked | App Functionality | Account number |
| Identifiers → Device ID | Linked | App Functionality | Notification token; random per-install numbers for app updates and ratings |
| Usage Data → Product Interaction | Linked | App Functionality | Favourites, "seen" list and saved plan of a signed-in guest |
| User Content → Other User Content | Not linked | App Functionality; Analytics | Chat messages, rating stars and comments, group names |
| Diagnostics → Other Diagnostic Data | Not linked | App Functionality | App-update results |

Everything else: **not collected**. In particular the profile picture stays on the phone, and there is no payment card,
contacts, browsing history, search history or audio.

Apple also requires clear permission before personal data goes to a third-party AI (guideline 5.1.2). The app asks, and
names Anthropic, before the first chat message.

## Google Play: Data safety

- Collects or shares user data: **Yes, collects. Shares: no.** Google (notifications, barcode scanner), Anthropic (chat),
  Smeetz (ticketing), the email provider and Shorebird (app updates) act for us as service providers. What a guest shows
  their own group, or the person they gift a ticket to, is the guest's own action.
- Encrypted in transit: **Yes.**
- Users can ask for deletion: **Yes** (Delete account in the app, and the web page from point 2).

| Data type | Collected | Optional? | Purposes |
|---|---|---|---|
| Personal info → Name, Email address, User IDs | Yes | Optional | App functionality; Account management; Advertising or marketing (only if ticked) |
| Location → Approximate and Precise | Yes | Optional | App functionality |
| Health and fitness → Health info | Yes (see point 1) | Optional | App functionality; Personalisation |
| Financial info → Purchase history | Yes | Optional | App functionality |
| Messages → Other in-app messages | Yes | Optional | App functionality |
| App activity → App interactions | Yes | Optional | App functionality |
| App activity → Other user-generated content | Yes | Optional | App functionality; Analytics |
| App info and performance → Diagnostics | Yes | Required | App functionality; Analytics |
| Device or other IDs | Yes | Required | App functionality; Analytics |

Photos and videos, contacts, files, calendar, audio and web history: **not collected**. The camera reads codes on the phone.

Do not mark the chat as "processed ephemerally": Anthropic keeps it for up to 30 days.

## Where each answer comes from

| What | When it leaves the phone |
|---|---|
| Name, email | Register or sign in |
| Position | Signed in with location allowed (cleared after 6 hours); or setting a group meeting spot (deleted the day after) |
| Access needs, favourites, "seen" list, saved plan | Signed in |
| Chat message and planner choices | Using the planning assistant, after agreeing. Our server keeps nothing; Anthropic deletes within 30 days (longer if flagged for breaking its rules, or by law) and does not train on it by default |
| Rating | Sending one: stars, optional comment, a hashed random number |
| Notification token | Notifications allowed (Android today; iPhone has none set up yet) |
| Barcode scanner diagnostics | Android only: Google's ML Kit reports device model, app version, speed and errors |
| App-update checks | Shorebird: app and patch versions, platform, a random per-install number |

Sources: [Apple's definitions](https://developer.apple.com/app-store/app-privacy-details/),
[Google's Data safety help](https://support.google.com/googleplay/android-developer/answer/10787469),
[ML Kit](https://developers.google.com/ml-kit/android-data-disclosure),
[Firebase](https://firebase.google.com/docs/android/play-data-disclosure),
[Shorebird](https://docs.shorebird.dev/system/what-shorebird-collects/),
[Anthropic retention](https://privacy.claude.com/en/articles/7996866-how-long-do-you-store-my-organization-s-data).
