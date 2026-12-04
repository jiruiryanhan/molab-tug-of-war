# Shipping to TestFlight

Everything in this file needs your Apple ID and your Google account, so it cannot be done
for you. The app itself is finished and builds; these are the account steps.

## 0. What blocks what

| Step | Needs | Rough time |
|---|---|---|
| Firebase config (online play) | a Google account | 10–15 min |
| Apple Developer Program | a paid membership ($99/yr) | minutes **if already enrolled**, 24–48 h if not |
| App Store Connect record | the membership | 5 min |
| Archive + upload | Xcode signed in to that team | 15 min + ~10 min processing |

Only the second row can bite: if you are not already enrolled, enrolment has to clear before
anything can go to TestFlight. Practice mode runs with no account at all, so a demo on your
own phone is always possible as a fallback (see the last section).

## 1. Firebase config — needed for online play

1. <https://console.firebase.google.com> → **Create a project** (e.g. `molab-tug-of-war`).
   Turn **Google Analytics off**; it is not used.
2. Project overview → the **iOS+** button → **Apple bundle ID**, exactly:
   `com.jiruiryanhan.molab.tugofwar`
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

## 2. Apple Developer Program

TestFlight needs a paid membership — a free Personal Team cannot upload builds.

* Already enrolled, or added to someone else's team (for example the class team)? Note the
  **Team ID** and go to step 3.
* Not enrolled: <https://developer.apple.com/programs/enroll/>. Approval is often same-day
  but can take one to two working days, so start it before anything else.

In Xcode: **Settings → Accounts → +** and sign in, then open the project, select the
**TugOfWar** target → **Signing & Capabilities** → tick *Automatically manage signing* and
pick the team. `DEVELOPMENT_TEAM` is deliberately left empty in git so it does not fight
with whichever account builds it.

**The NFC capability is the one likely snag.** The app ships with the NFC entitlement, and
the App ID must have *NFC Tag Reading* enabled. Automatic signing adds it when your account
may change the App ID; on a team where you cannot, signing fails with a provisioning error.
Fix in ten seconds by deleting these lines from `TugOfWar/TugOfWar.entitlements`:

```xml
<key>com.apple.developer.nfc.readersession.formats</key>
<array><string>NDEF</string><string>TAG</string></array>
```

The NFC buttons then report "not available" and everything else is unchanged. Room codes
and AirDropped links still work.

## 3. App Store Connect record

<https://appstoreconnect.apple.com> → **Apps → +** → **New App**

* Platform **iOS**, name e.g. `Tug of War` (must be unique across the store; add a suffix if
  it is taken — the TestFlight name does not have to match the home-screen name)
* Primary language, bundle ID `com.jiruiryanhan.molab.tugofwar`, SKU anything (`tugofwar01`)
* User access: Full Access

## 4. Archive and upload

In Xcode: destination **Any iOS Device (arm64)** → **Product → Archive** → Organizer opens →
**Distribute App → TestFlight (Internal Only)** (or *App Store Connect → Upload*) → Next
through the signing sheet → Upload.

Then in App Store Connect → your app → **TestFlight**: the build shows *Processing* for
five to twenty minutes. Export compliance is already answered in `Info.plist`
(`ITSAppUsesNonExemptEncryption = false`), so no questionnaire. Add yourself to **Internal
Testing → App Store Connect Users** and the invite arrives in the TestFlight app.

Version and build live in the project: `MARKETING_VERSION` (1.0) and
`CURRENT_PROJECT_VERSION` (1). Every upload needs a build number no one has used before, so
bump `CURRENT_PROJECT_VERSION` for the second upload.

### What to test (paste into TestFlight's notes)

```
Practice with Bots works offline. For online play, two phones: one taps Create a Room,
the other types the 4-letter code or opens the AirDropped link. Rounds are played in
landscape. Tilt the phone toward the TUG! arrow to pull; swipe or tap for a burst.
Team Linear: pull the knot past your goal line. Circular: a ring-shaped ledge with a
growing hole in the middle and a pit outside — go over either edge and you are out.
```

## Fallback if the membership is not ready

A free Personal Team can still install on your own iPhone for a demo, with two changes:
delete the NFC entitlement (above) and accept that the build expires after seven days.
Plug the phone in, pick it as the destination, and Run. Online play still works as long as
the Firebase plist is in place; it is TestFlight distribution specifically that needs the
paid membership.
