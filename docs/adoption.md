# Adopting mobile-release

From nothing to a TestFlight and Play build, for a Flutter or a Compose Multiplatform app.

## 1. Add the plugin

`Gemfile` at the root of the app's repository:

```ruby
source "https://rubygems.org"

gem "fastlane-plugin-mobile_release", git: "https://github.com/Curtis-apps/mobile-release.git", tag: "v1"
```

Run `bundle install` and commit `Gemfile.lock`. The `mobile-release` command is now available
with `bundle exec mobile-release --help`. No Fastfile is needed; if the app already has one, its
lanes can call the actions (`mobile_release_build`, `mobile_release_testflight`, ...) instead.

## 2. Describe the app in `release.yml`

Start from [`examples/flutter/release.yml`](../examples/flutter/release.yml) or
[`examples/cmp/release.yml`](../examples/cmp/release.yml), then check it:

```bash
bundle exec mobile-release check
```

Errors name the field (`release.yml: apps.example.ios.bundle_id is required`).

- **Apps:** one entry per store app. A flavor can carry the environment's name: `brand{Env}` is
  `brandProduction` in `production`.
- **Per-app values:** `{app}`, `{env}` and `{Env}` in an environment's `config` and `target` are filled
  per app (`env/{app}/{env}/env.{app}{Env}.json`); `id_suffix: .uat` changes every bundle id and package in
  that environment; `firebase.app_ids.<app>.<ios|android>` holds the Firebase ids.
- **Steps before building:** `hooks.before_build` runs a command before every build (generated code,
  configuration files written from secrets) with `APP`, `ENVIRONMENT`, `PLATFORM` and `FLAVOR` set. In CI,
  pass what it needs as the `BUILD_SECRETS` secret of `ship.yml`.
- **Environments:** where each platform goes (`testflight`, `play`, `firebase` or `none`) and the
  config file the build reads (Flutter: `--dart-define-from-file`; Compose Multiplatform: a
  `key=value` file passed to Gradle and xcodebuild, see
  [`examples/cmp/README.md`](../examples/cmp/README.md)).

## 3. Prepare the projects

**iOS.** Nothing to install on the build machine: archives and exports are signed with the App
Store Connect API key and automatic signing, and Apple manages the certificates. Make sure the
bundle id exists in the developer account and the app record exists in App Store Connect.

**Android.** Release signing reads the upload keystore from the environment. In
`android/app/build.gradle(.kts)`:

```kotlin
signingConfigs {
    create("release") {
        storeFile = System.getenv("ANDROID_KEYSTORE_PATH")?.let { file(it) }
        storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
        keyAlias = System.getenv("ANDROID_KEY_ALIAS")
        keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
    }
}
buildTypes { getByName("release") { signingConfig = signingConfigs.getByName("release") } }
```

Bundles signed with the debug key are refused before upload. Google Play requires the first
bundle of a new app to be uploaded in Play Console by hand; after that the pipeline uploads.

## 4. Credentials

Never in the repository or in `release.yml`.

| Variable | For | Where to get it |
|---|---|---|
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_CONTENT` | TestFlight, App Store, signing | App Store Connect → Users and Access → Integrations → API key with App Manager access; content is the `.p8` text |
| `PLAY_JSON_KEY` | Google Play | Service account JSON with release access to the app in Play Console |
| `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` | Android signing (CI) | `base64 -i upload.keystore` |
| `FIREBASE_SERVICE_ACCOUNT` | Firebase App Distribution | Service account JSON with the App Distribution Admin role |
| `ANTHROPIC_API_KEY` (optional) | Store release notes drafted by Claude | Claude Console API key; without it the draft is the plain list of changes |
| `FIREBASE_APP_ID_IOS`, `FIREBASE_APP_ID_ANDROID` | Firebase App Distribution | Firebase console → Project settings (not secret, per environment) |

In CI, set them as repository or organisation secrets. A key for one App Store Connect team reaches
every app of that team: a repository in another GitHub organisation should get a narrowly scoped
key, never a copy of the team key.

On a Mac, keep them in the keychain instead of a shell profile; the CLI reads the missing ones from
service `mobile-release`:

```bash
security add-generic-password -s mobile-release -a ASC_KEY_CONTENT -w "$(cat AuthKey_ABC123.p8)"
```

### Manual iOS signing on a shared Mac

Automatic signing with the API key needs Apple to hand this machine a development certificate,
which fails on a shared self-hosted Mac whose private key lives elsewhere. `ship.yml` can sign with a
distribution certificate and provisioning profile you already have instead: pass
`IOS_DISTRIBUTION_CERT_BASE64` (a `.p12`), `IOS_P12_PASSWORD` and `IOS_PROVISIONING_PROFILE_BASE64`
(the profile of this app and environment). The iOS job then runs `mobile-release signing install`
(host lock, per-job keychain, profile installed), archives with only the app target switched to
manual signing, exports with that profile, and always runs `signing cleanup` (keychain, profile and
lock removed). Without the certificate secret, signing stays automatic.

## 5. Ship from a laptop

```bash
bundle exec mobile-release ship --platform all --app example --env staging
bundle exec mobile-release ship --platform ios --app example --env production --notes "Faster sync"
```

`ship` computes the build number once (latest TestFlight build and highest Play version code, plus
one), builds, then uploads to the environment's destination: TestFlight (waiting for processing),
the Play track in `release.yml`, or Firebase.

## 6. Ship from CI

`ship.yml` also takes `build-number` (use this number instead of the computed one; the caller keeps it
monotonic) and `gradle-opts` (GRADLE_OPTS for the Android job).

Copy [`examples/workflows/release.yml`](../examples/workflows/release.yml) to
`.github/workflows/release.yml` and change the app name. It:

- ships a staging build to Firebase on every push to `main`;
- opens a release pull request on demand (`prepare`), and ships to production when it is merged;
- promotes to production on demand, behind a GitHub environment named `production` with required
  reviewers (Settings → Environments).

Runners: iOS jobs need macOS (`macos-15` by default, or self-hosted labels through `ios-runner`,
for example `'["self-hosted","macOS"]'`); Android jobs run on Linux (`android-runner`). The
build-number and tag jobs (and `prepare`/`promote`) take `utility-runner`, `ubuntu-24.04` by default;
they need Ruby and Bundler. On a self-hosted runner the setup action uses the Ruby already installed
when it matches `ruby-version`, instead of `ruby/setup-ruby`, which only supports GitHub-hosted
images. The preflight step fails early with what a self-hosted runner is missing.

## 7. Keep the store listing in the repository

Copy [`examples/flutter/store/example`](../examples/flutter/store/example) to `store/<app>/` next to
`release.yml`: one folder per locale with `name.txt`, `subtitle.txt`, `short_description.txt`,
`description.txt`, `keywords.txt`, `promotional_text.txt`, `release_notes.txt`, plus `urls.yml`,
`category.yml` and `review.yml` for the whole app. One tree feeds both stores.

```bash
bundle exec mobile-release listing check --app example          # every text against both stores' limits
bundle exec mobile-release listing sync --app example --platform all
```

`sync` reads what each store shows first and uploads only when a text differs, naming the fields it
changed. Release notes are not uploaded here: they travel with the binary. The App Store review demo
password is read from the environment variable named in `review.yml` (`demo_password_env`).

## 8. Release notes

Notes for testers are generated on every build from the pull requests merged since the app's last
tag (`<app>-v<version>`), grouped by the story or issue each one closes, so a feature landed as a
stack of pull requests is one line. Pull requests typed `chore`, `ci`, `test`, `build` or `docs`
(configurable in `release.yml` under `notes.exclude_types`) and those labelled `no-release-notes`
are left out.

```bash
bundle exec mobile-release notes --app example                  # tester notes
bundle exec mobile-release notes --app example --for store      # "What's New" per locale
```

`prepare` writes the store draft into `store/<app>/<locale>/release_notes.txt` in the release pull
request, so it is reviewed with the version bump. With `ANTHROPIC_API_KEY`, Claude (`claude-opus-5-5`,
or `MOBILE_RELEASE_NOTES_MODEL`) rewrites the changes for users within 500 characters; without it,
or if Claude's text does not fit, the draft is the plain list.

## 9. Store screenshots

Screenshots are captured from the running app, composed with a caption per locale, reviewed in the
release pull request and uploaded when they change. The agent skill in
[`skills/store-assets`](../skills/store-assets/SKILL.md) walks through planning and captions.

1. Add a `screenshots` environment with fixed demo data, and the `screenshots` section of
   `release.yml` (simulator name, emulator serial, accent colour).
2. One Maestro flow per screenshot in `maestro/store/` (see
   [`examples/flutter/maestro/store`](../examples/flutter/maestro/store)), ending in
   `takeScreenshot: NN_name` (a relative name).
   Flutter apps can use `driver: entrypoint` instead, with an entry point like
   [`examples/flutter/lib/main_screenshots.dart`](../examples/flutter/lib/main_screenshots.dart)
   set as the screenshots environment's `target`.
3. Captions in `store/<app>/<locale>/screenshots.yml`.

```bash
bundle exec mobile-release screenshots all --app example       # capture and compose
bundle exec mobile-release prepare --app example --bump minor --screenshots   # with a gallery in the PR
bundle exec mobile-release screenshots upload --app example --platform all
```

Capture needs a Mac with Xcode for iOS and a running Android emulator; composing needs Chrome or
Chromium (`CHROME_PATH`). Uploads use the stores' checksum sync, so unchanged images are skipped.

## 10. Promote

```bash
bundle exec mobile-release promote --platform android --app example --rollout 0.1
bundle exec mobile-release promote --platform ios --app example --version 1.4.0 --build-number 2052
```

Android moves the latest release of `play.track` to production (staged when the rollout is below
1). iOS submits the build for review; releasing it after approval stays a manual step in App Store
Connect.
