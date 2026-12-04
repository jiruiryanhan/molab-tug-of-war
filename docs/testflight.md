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

**NFC is off by default.** A free Personal Team cannot use NFC Tag Reading at all, and on a
paid team the App ID needs that capability enabled, which is one more thing that can fail at
signing time. So `TugOfWar/TugOfWar.entitlements` ships empty. The NFC buttons report "not
available"; room codes and AirDropped links are unaffected.

To turn NFC back on once signing works, copy the kept entitlement back:

```bash
cp docs/TugOfWar-with-NFC.entitlements TugOfWar/TugOfWar.entitlements
```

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

## If the paid membership is stuck

Xcode saying *"Unable to process request - PLA Update available"* means the Account Holder
has not accepted the current Program License Agreement — and if accepting it errors with
*"There was a problem processing your request"*, the membership itself is usually in a
lapsed or renewal-pending state. Check **developer.apple.com/account → Membership details**:
if it is anything other than Active, the agreement cannot be signed until that clears, and
Apple Support is the only route. Through late 2026 the developer forums are full of
enrolments and renewals stuck for one to three weeks with no reply, so do not plan a
deadline around it.

Worth trying first, in order, because each takes a minute:

1. Accept the agreement in **Safari**, in a private window, with extensions disabled.
2. If a banner asks for a card on file, add one — a membership that cannot auto-renew can
   block the agreement.
3. Sign out and back in at developer.apple.com, then quit and reopen Xcode.

## Fallback that needs no paid membership

A free Personal Team installs on your own iPhone for a demo. In Xcode pick your Personal
Team, give the app a bundle ID nobody has registered (for example
`com.<yourname>.molab.tugofwar2`), plug the phone in, choose it as the destination and Run.
The build stops working after seven days, which is fine for a demo. Online play still works
as long as the Firebase plist is in place — it is TestFlight *distribution* that needs the
paid membership, not running the app.

`docs/demo/` holds screen recordings of both arenas, so there is something to show even if
no device signing works at all.
