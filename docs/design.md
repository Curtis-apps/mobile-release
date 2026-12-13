# Design

Status: draft · December 2026

## Problem

A team with several mobile apps tends to grow one release setup per app: a fastlane folder copied
from the last project, a CI workflow, local scripts, provisioning profiles pasted into secrets. The
copies drift, profiles expire every year, and every new app repeats the work. Release notes are
written by hand; store screenshots are composed by hand and copied into two folder layouts.

## Goal

From a merged main branch to the stores, for Flutter and Compose Multiplatform alike:

- build signed binaries and upload them (TestFlight, Google Play tracks, Firebase App Distribution);
- keep the store listing as code and sync only what changed;
- draft release notes from the merged pull requests;
- capture and compose store screenshots from the running app;
- run the same code on a laptop and in CI.

Two steps stay human: approving the release pull request (texts and screenshots), and promoting to
production or submitting for App Store review.

Not in scope: submitting for review without a person, storing secrets, replacing an app's own CI.

## Building is per framework, shipping is not

| Step | Flutter adapter | Compose Multiplatform adapter |
|---|---|---|
| iOS archive | `flutter build xcarchive --build-number N` | `xcodegen generate` when there is a `project.yml`, then `xcodebuild archive` with `CURRENT_PROJECT_VERSION=N` |
| Android bundle | `flutter build appbundle --build-number N` (or `apk`) | `./gradlew :<module>:bundleRelease -PversionCode=N` (or `assembleRelease`) |
| Environment config | `--dart-define` / `--dart-define-from-file` | Gradle properties and an xcconfig |
| Version name | `pubspec.yaml` | `release.yml` |

Everything after the archive and the bundle is shared.

## Pieces

- **fastlane plugin** (this gem): lanes for build, ship, listing, notes and screenshots.
- **CLI** `mobile-release`: a thin wrapper over the lanes, so laptops and CI run the same code.
- **Reusable workflows** `prepare`, `ship`, `promote`, called with `uses:` and a pinned major tag.
- **Screenshot composer**: an HTML template rendered with headless Chrome.

## Per-app configuration: `release.yml`

```yaml
framework: flutter            # flutter | cmp
version: 1.2.0                # cmp only; flutter reads pubspec.yaml
apps:
  example:
    ios:     { bundle_id: com.example.app, team_id: ABCDE12345, scheme: Runner }
    android: { package: com.example.app, module: app }
environments:
  staging:
    config: env/staging.json
    ios: firebase             # firebase | testflight
    android: firebase
  production:
    config: env/production.json
    ios: testflight
    android: play
testflight: { groups: [Internal] }
play: { track: internal }
locales: [en-US, es-ES]
notes: { exclude_types: [chore, ci, test, build, docs] }
screenshots:
  environment: screenshots    # a build environment with fixed demo data
  flows: maestro/store
```

Secrets come from the environment, never from this file: `ASC_KEY_ID`, `ASC_ISSUER_ID`,
`ASC_KEY_CONTENT`, `PLAY_JSON_KEY`, `ANDROID_KEYSTORE_BASE64` and its passwords,
`FIREBASE_SERVICE_ACCOUNT`, `ANTHROPIC_API_KEY`. Locally the CLI reads them from the keychain.

## Signing

- **iOS:** archive signed with the App Store Connect API key, then export with the same key:
  `xcodebuild archive` and `xcodebuild -exportArchive`, both with `-allowProvisioningUpdates` and
  the `-authenticationKey*` flags, automatic signing. Apple manages the development and
  distribution certificates and creates the profiles: no `.p12` or profiles in secrets, no per-run
  keychain, no yearly profile rotation.
  **Confirmed by the REL-0 spike** on a GitHub-hosted Mac with no identities and no Apple account:
  - an archive signed with the key exports for the App Store with push and Sign in with Apple
    entitlements kept (`aps-environment` becomes `production`), signed by a cloud-managed
    Apple Distribution certificate;
  - an archive built without signing (`--no-codesign`) exports but loses every entitlement, so it
    is not used;
  - Apple's provisioning API timed out once in three runs: archive and export retry on that.
  Consequence for adapters: `flutter build xcarchive` cannot pass the key, so the Flutter adapter
  runs `flutter build ios --config-only` and then `xcodebuild archive` itself.
- **Android:** upload keystore from secrets in the job's temp directory; Play App Signing holds the
  app key; debug-signed bundles are refused.
- **Keys across organisations:** a team key reaches every app of the team. A repository in another
  organisation gets a narrowly scoped key or releases from the CLI, never a copy of the team key.

## Build numbers

Computed once per release as `max(latest TestFlight build, highest Play version code) + 1` and
passed to both platform jobs. Firebase-only builds use minutes since epoch.

## Store listing as code

`store/<app>/<locale>/` holds name, subtitle, descriptions, keywords, promotional text, release
notes and screenshot captions; `review.yml`, `urls.yml` and `category.yml` sit beside the locales.
The plugin generates the `deliver` and `supply` layouts and uploads only what changed. Store limits
are checked first (Play release notes 500, short description 80; App Store keywords 100, subtitle 30,
What's New 4000). The App Store version must be editable; `ship` checks before uploading.

## Release notes

Source: pull requests merged since the last release tag, grouped by the issue they reference (so a
feature landed as a stack of pull requests is one entry), excluding configured types and the
`no-release-notes` label.

- **Testers** (TestFlight "What to test", Firebase): automatic, grouped list with build and commit.
- **Stores**: Claude rewrites user-visible changes per locale within each store's limit; the draft
  lands in `release_notes.txt` in the release pull request for review. Plain list without a key.

## Screenshots

Maestro flows in the app repo capture each screen per locale on an iPhone 6.9" simulator and an
Android emulator, from a build in the app's `screenshots` environment (fixed demo data). An HTML
template composes them (accent colour, device frame, caption) to each store's size, plus the Play
feature graphic. `prepare` posts a before/after gallery in the release pull request; only changed
images are uploaded.

## Flow

1. **Prepare** opens `release/<app>-x.y.z` with the version bump, the notes draft and screenshots.
2. **Review and merge** (human).
3. **Ship** on merge: tag and GitHub Release, build, upload, then listing, notes and screenshots that
   changed; waits for App Store Connect processing.
4. **Promote** behind a GitHub environment with reviewers: Play production with staged rollout, App
   Store submission (human).

## Runners

Self-hosted Macs where available, with a preflight for Xcode, Ruby and the Android SDK. Otherwise
GitHub-hosted macOS runners or the CLI on a laptop. Same code either way.

## Delivery plan

| Story | Scope | Blocked by |
|---|---|---|
| REL-0 | Scaffold, CI, release tagging; iOS signing spike | none |
| REL-1 | Config, build numbers, iOS / Android / Firebase uploads | REL-0 |
| REL-2 | Flutter and Compose Multiplatform adapters | REL-1 |
| REL-3 | Store listing as code | REL-1 |
| REL-4 | Release notes | REL-3 |
| REL-5 | Screenshots | REL-3 |
| REL-6 | CLI and reusable workflows | REL-1, REL-2 |
