# Play Console setup

Answers and steps for publishing `com.sheersh.arrdeck`. The engineering side is done; the items under "In Play Console" need you, signed in to Play Console.

## Done in the repo

- **Upload key.** `~/.keystores/arrdeck-release.jks` (alias `arrdeck`, CN=ArrDeck), referenced by `apps/flutter/android/key.properties`. Both are git-ignored. Back them up outside this machine.
- **Play build.** `tool/build_play.sh` builds `apps/flutter/build/app/outputs/bundle/release/app-release.aab` and audits it. It fails if the bundle is debug-signed or still contains the updater, storage permissions or Firebase.
  - The Play channel (`ORG_GRADLE_PROJECT_channel=play`, `--dart-define=PLAY=true`) removes the GitHub APK updater: no `REQUEST_INSTALL_PACKAGES`, `INSTALL_PACKAGES` or storage permissions, no update file provider, no GitHub update check.
  - Firebase Cloud Messaging (pulled in by `live_activities`, an iOS-only feature) is excluded from every Android build.
  - Native debug symbols are bundled for Play crash reports. All 64-bit native libraries are 16 KB-aligned.
- **Version code.** Play uses the pubspec build number (`0.4.2+9` gives version code 9). Raise it for every upload.

## In Play Console

1. **App signing.** Setup → App signing: use Google-generated app signing key. The key in `key.properties` becomes your upload key when you upload the first bundle.
2. **Internal testing.** Testing → Internal testing → Create release, upload `app-release.aab`, add yourself as a tester, roll out. Install from the Play link and check that it opens, connects, and that demo mode works.
3. **Privacy policy.** Policy → App content → Privacy policy:
   `https://arrdeck.sheershjaiswal.in/privacy` (saved)
4. **Sign-in details (App access).** Saved as "Yes, restricted", with one set named "Demo mode (no account needed)" that gives full access:
   > ArrDeck has no accounts or sign-in. It connects to media servers (Sonarr, Radarr, qBittorrent, Jellyfin and similar) that users run themselves, so normal use needs a server address and API key. To review without a server: on the first-launch welcome screen, tap "Explore with demo data" below "Add a service". Every screen (Home, Queue, Library, Calendar, search, indexers, requests) then shows built-in sample data. Tap "Connect my server" in the banner at the top to leave demo mode.

   The demo button ships in release builds from 0.2.0+5 on. Earlier builds only showed it in debug.
5. **Ads.** No. **Advertising ID:** No (saved; no AD_ID permission in the merged manifest).
6. **Content rating.** Category: Utility, Productivity, Communication, or Other. Answer No to violence, sexual content, profanity, drugs, gambling, user-to-user communication and location sharing. The app shows titles and posters from the user's own library; it does not host or provide content.
7. **Target audience.** 18 and over only (saved).
8. **Data safety.** Saved as no data collected or shared.
   - Does the app collect or share user data? **No.** The developer receives nothing. Server addresses and credentials are stored on the device and sent only to servers the user configured.
   - This is your call to confirm: Google counts data as "collected" only when it leaves the device to the developer or a third party. If you're unsure, the conservative alternative is to declare "App info and performance: none" and "Personal info: none", which still ends as no data collected.
9. **Foreground service.** If Console asks for a foreground-service declaration, the permission comes from WorkManager (background refresh). The type is `shortService`, used for brief background work checking the user's own servers.
10. **Government apps, financial features, health, news, COVID-19.** Not applicable.
11. **Store listing.** Already saved. Keep screenshots to demo data or media you have rights to, and describe the app as a client for your own servers.
12. **Closed testing (personal accounts made after Nov 13, 2023).** 12 testers opted in for 14 continuous days before you can apply for production access.

## Automated deploys (GitHub Actions + fastlane)

`.github/workflows/play.yml` builds the bundle with `tool/build_play.sh` and uploads it with fastlane (`apps/flutter/android/fastlane`).

- **Push a tag** `vX.Y.Z` that matches the pubspec version → uploads to internal testing, then promotes that build to closed testing (alpha). Testers join through the arr-deck@googlegroups.com group (see the website's "Test ArrDeck on Android" section).
- **Run it by hand** (Actions → Deploy to Google Play → Run workflow) to pick the track (internal, alpha, beta, production) and whether to roll out or leave a draft.
- **Promote without rebuilding.** Run it by hand with *Promote from* set (internal, alpha or beta) and *Play track to release to* set to the destination. It skips the build and copies the release already on that track, release notes included. Leave *version code* blank to take that track's live release, or enter one when the track has several. Play rejects uploading a version code twice, so use this, not a second build, to move a build to closed testing.
- The service account can release to testing tracks only. Promoting or releasing to production fails until you also grant it "Release to production" for ArrDeck in Play Console → Users and permissions.
- Release notes come from `apps/flutter/android/fastlane/metadata/android/en-IN/changelogs/<versionCode>.txt`. Add one per version.
- Raise the build number in `pubspec.yaml` for every upload. Play rejects a version code it has seen.

### One-time setup

1. **Service account.** In Google Cloud Console, pick or create a project, enable the *Google Play Android Developer API*, create a service account, and add a JSON key. Download it.
2. **Grant it access in Play Console.** Users and permissions → Invite new users → the service account's email. Under App permissions add ArrDeck with "Release apps to testing tracks" (and "Release to production" if you want the workflow to ship production). Access can take a few minutes to apply.
3. **GitHub secrets.** From the repo root, with `gh` signed in to the ChromaBeast account:
   ```bash
   tool/play_secrets.sh ~/Downloads/play-service-account.json
   ```
   It sets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` (from `android/key.properties`) and `PLAY_SERVICE_ACCOUNT_JSON`. Delete the downloaded JSON afterwards.
4. **Check it.** Run the workflow by hand with track `internal` and status `draft`; a draft release should appear in Play Console.
