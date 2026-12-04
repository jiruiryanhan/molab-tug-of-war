# Running it on phones, and shipping later

The app is finished and builds. What is left is account setup, and only two things are
actually needed to play and demo it:

1. a Firebase config file, for online play
2. a cable and Xcode, to put it on a phone

TestFlight is **not** needed for either. It is covered at the end for when the developer
account is working again.

## 1. Firebase config — needed for online play

1. <https://console.firebase.google.com> → **Create a project** (e.g. `molab-tug-of-war`).
   Turn **Google Analytics off**; it is not used.
2. Project overview → the **iOS+** button → **Apple bundle ID**, matching whatever the
   Xcode target uses. With the paid team that is `com.jiruiryanhan.molab.tugofwar`; with a
   free Personal Team it has to be something unregistered, e.g.
   `com.jrhan.molab.tugofwar2`. **The two must match**, or Firebase logs a bundle mismatch.
3. **Register app** → download `GoogleService-Info.plist`. Skip every SDK step that follows
   (Swift Package Manager already has the SDK) → *Continue to console*.
4. **Build → Authentication → Get started → Sign-in method → Anonymous → Enable → Save.**
5. **Build → Realtime Database → Create Database** (any location, *locked mode*).
   It must be Realtime Database, **not** Firestore.
6. That database's **Rules** tab → paste the contents of `database.rules.json` → **Publish**.
7. **Project settings (gear) → General → Your apps → download `GoogleService-Info.plist`
   again.** The first download has no `DATABASE_URL`, because the database did not exist yet.
8. Put the file at `TugOfWar/GoogleService-Info.plist`. It is git-ignored on purpose; the
   synchronized folder picks it up with no Xcode step.

The home screen's orange warning turns into "Signed in anonymously" once it is in place.

## 2. On a phone, with a free Personal Team

This needs no paid membership, no agreements and no payment method.

1. Xcode → target **TugOfWar** → **Signing & Capabilities** → *Automatically manage
   signing*, Team = your **Personal Team**.
2. Set **Bundle Identifier** to something nobody has registered, e.g.
   `com.jrhan.molab.tugofwar2`.
3. Plug the iPhone in, pick it as the destination, **Run**.
4. On the phone the first time: **Settings → General → VPN & Device Management** → trust
   your developer certificate.

The build stops working after seven days; running again from Xcode renews it.

**Two phones, for an online demo:** plug in the second phone and Run onto it as well. Both
get provisioned from the same Mac, so a real two-player round works with no TestFlight.
They need the same `GoogleService-Info.plist` build, which they get automatically since it
is the same Xcode project.

NFC is off by default — a Personal Team cannot use NFC Tag Reading at all. The NFC buttons
report "not available"; room codes and AirDropped links are unaffected. To turn it back on
once a paid team works:

```bash
cp docs/TugOfWar-with-NFC.entitlements TugOfWar/TugOfWar.entitlements
```

## 3. TestFlight, once the developer account works

On 3 Dec 2026 the account was stuck for several hours on:

* Xcode: *"Unable to process request - PLA Update available"*
* developer.apple.com, accepting the agreement: *"There was a problem processing your
  request"*
* account.apple.com, adding a card: *"Cannot Add Payment Method — Contact Apple Support"*

It cleared after adding a payment method and accepting the agreement. If it happens again,
these are the routes that work for other people in the same state:

* The **Apple Developer app** on iPhone (Account tab) can present the agreement and renew
  the membership when the website refuses. It is a different code path.
* iPhone **Settings → your name → Subscriptions** → *Apple Developer*, to renew there.
* Check the Apple ID's **country/region matches the card's**; a mismatch makes the
  subscription disappear from the App Store.
* Apple Developer Support by **phone/callback** (<https://developer.apple.com/contact/>).
  The web form has gone unanswered for weeks for many people through November 2026.

**A registered device is only needed to Run on a phone, not to archive.** If Xcode says
*"Your team has no devices from which to generate a provisioning profile"*, plug an iPhone
in and press *Try Again*; Xcode registers it. Archiving for TestFlight uses a distribution
profile, which needs no devices at all.

Once the account is healthy, the upload itself is short. The project is already prepared:
`ITSAppUsesNonExemptEncryption = false` skips the export questionnaire, the display name is
set, and an unsigned Release archive for `generic/platform=iOS` has been verified to build.

1. <https://appstoreconnect.apple.com> → **Apps → +** → **New App**, bundle ID as above.
2. Xcode → destination **Any iOS Device (arm64)** → **Product → Archive** → **Distribute
   App → TestFlight**.
3. Bump `CURRENT_PROJECT_VERSION` for every upload after the first.

### What to test (paste into TestFlight's notes)

```
Practice with Bots works offline. For online play, two phones: one taps Create a Room,
the other types the 4-letter code or opens the AirDropped link. Rounds are played in
landscape. Tilt the phone toward the TUG! arrow to pull; swipe or tap for a burst.
Team Linear: pull the knot past your goal line. Circular: a ring-shaped ledge with a
growing hole in the middle and a pit outside - go over either edge and you are out.
```
