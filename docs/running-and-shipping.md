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
set, and the whole archive-and-export path has been run end to end.

**Verified on 4 Dec 2026.** Both steps succeed from the command line with no Xcode UI, and
`-allowProvisioningUpdates` creates the distribution certificate and the App Store profile
on its own:

```bash
xcodebuild -project TugOfWar.xcodeproj -scheme TugOfWar -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/TugOfWar.xcarchive \
  -allowProvisioningUpdates archive
```

```bash
xcodebuild -exportArchive -archivePath build/TugOfWar.xcarchive \
  -exportPath build/export -exportOptionsPlist ExportOptions.plist \
  -allowProvisioningUpdates
```

with `ExportOptions.plist`:

```xml
<dict>
  <key>method</key>        <string>app-store-connect</string>
  <key>teamID</key>        <string>48UG39GUGA</string>
  <key>uploadSymbols</key> <true/>
  <key>destination</key>   <string>export</string>
  <key>signingStyle</key>  <string>automatic</string>
</dict>
```

The archive itself is signed *Apple Development*; the export is what re-signs it. Check the
result rather than trusting it -- the .ipa must say `Apple Distribution` and
`beta-reports-active`, or TestFlight will reject it:

```bash
cd build && unzip -q export/TugOfWar.ipa && codesign -dvv Payload/TugOfWar.app
```

A correct one reports `Authority=Apple Distribution: ... (48UG39GUGA)`,
`get-task-allow => false`, `beta-reports-active => true`, and the profile
`iOS Team Store Provisioning Profile: com.jiruiryanhan.molab.tugofwar`. The 1.0 (1) build
came out at 2.6 MB.

### Uploading without the Xcode UI

Uploading needs App Store Connect credentials, which the archive and export steps do not.
An **App Store Connect API key** is the only route that does not put a password on a command
line, and it also works for the TestFlight steps afterwards:

1. App Store Connect -> **Users and Access -> Integrations -> App Store Connect API ->
   Team Keys -> +**, role **App Manager**.
2. Download `AuthKey_XXXXXXXXXX.p8` -- Apple allows this once -- and move it to
   `~/.appstoreconnect/private_keys/`.
3. Note the **Key ID** (10 characters) and the **Issuer ID** (a UUID). Neither is secret;
   the `.p8` is.

An app record has to exist first; the API cannot create one. **Apps -> + -> New App**, iOS,
bundle ID `com.jiruiryanhan.molab.tugofwar`, any SKU.

```bash
xcrun altool --list-apps --apiKey <KEYID> --apiIssuer <ISSUERID>
```

```bash
xcrun altool --validate-app -f build/export/TugOfWar.ipa -t ios --apiKey <KEYID> --apiIssuer <ISSUERID>
```

```bash
xcrun altool --upload-app -f build/export/TugOfWar.ipa -t ios --apiKey <KEYID> --apiIssuer <ISSUERID>
```

Validate before uploading: a rejected upload still consumes the build number. Processing on
Apple's side takes a few minutes, after which the build shows up under TestFlight.

For the internal testing group, `xcrun altool --generate-jwt --apiKey <KEYID> --apiIssuer
<ISSUERID>` prints a bearer token for the App Store Connect REST API, so the group and the
build assignment can be done with `curl` against `api.appstoreconnect.apple.com` instead of
clicking through the site. Internal testers are App Store Connect users, up to 100, and they
need no review.

**Bump `CURRENT_PROJECT_VERSION` for every upload after the first** -- a build number cannot
be reused even if the upload failed.

### What to test (paste into TestFlight's notes)

```
Practice with Bots works offline. For online play, two phones: one taps Create a Room,
the other types the 4-letter code or opens the AirDropped link. Rounds are played in
landscape. Two teams on one rope: pull the knot past your goal line. Lift your end of the
phone and flick it toward the TUG! arrow, again and again; holding it at an angle does
nothing. Swipe or tap works too.
```
