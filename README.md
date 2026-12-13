# mobile-release

One release pipeline for Flutter and Compose Multiplatform apps: from a merged main branch to
TestFlight, Google Play and Firebase App Distribution, with the store listing, release notes and
screenshots kept as code and generated.

> Status: build, signing and uploads work; store listing, release notes and screenshots are in
> progress. Start with the [adoption guide](docs/adoption.md); the [design](docs/design.md) has the plan.

## What it will do

- Build with a small adapter per framework (Flutter, Compose Multiplatform), then ship the same
  way for both.
- Sign iOS builds with an App Store Connect API key and automatic signing: no certificates or
  provisioning profiles in secrets.
- Take build numbers from the stores, so manual uploads and renamed workflows never collide.
- Upload to TestFlight (and distribute to groups), Google Play tracks and Firebase.
- Keep the listing in `store/<app>/<locale>/` and sync only what changed.
- Draft release notes from the merged pull requests: automatic notes for testers, reviewed copy for
  the stores.
- Capture screenshots with Maestro, compose them from an HTML template, review them in the release
  pull request, upload only the changed ones.
- Run the same code from a laptop (`mobile-release` CLI) and in CI (reusable GitHub workflows).

## Actions available so far

| Action | Does |
|---|---|
| `mobile_release_config` | Loads and validates `release.yml` (see `examples/`) |
| `mobile_release_build` | Builds a signed `.xcarchive` (archived with the API key and automatic signing) or an `.aab`/`.apk` with the framework's adapter, using the environment's flavor, entry point and config |
| `mobile_release_build_number` | Next build number: from TestFlight and every Play track, or minutes since epoch for Firebase-only builds; `MOBILE_RELEASE_BUILD_NUMBER` pins it for a whole release |
| `mobile_release_export_ios` | Exports a signed archive for the App Store with the App Store Connect API key, retrying on Apple's transient errors |
| `mobile_release_testflight` | Uploads, waits for processing, distributes to `testflight.groups` with "What to test" |
| `mobile_release_play` | Uploads a signed `.aab` to `play.track` with release notes per locale and `play.rollout`; refuses debug-signed bundles |
| `mobile_release_promote` | Moves a Play track to production (staged at `play.rollout`), or submits an iOS build for App Store review without releasing it |
| `mobile_release_listing` | Syncs `store/<app>/` (texts, URLs, category, review notes) to the App Store or Google Play, only when a text differs from the store's |
| `mobile_release_firebase` | Sends an `.ipa`, `.apk` or `.aab` to the environment's Firebase groups |

Release notes for testers come from the pull requests merged since the app's last tag
(`<app>-v<version>`), grouped by the story or issue they close: `mobile-release notes --app example`.
`mobile-release tag` (or `tag: true` in the ship workflow) creates that tag and a GitHub Release.
`mobile-release notes --for store` drafts the stores' "What's New" per locale (with Claude when
`ANTHROPIC_API_KEY` is set), and `prepare` puts that draft in the release pull request.

The `mobile-release` command runs them without a Fastfile: `mobile-release ship --platform all --app example --env production`
(see `mobile-release --help`).

Credentials come only from the environment (on macOS, missing ones are read from the keychain, service `mobile-release`): `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_CONTENT` (or
`ASC_KEY_PATH`), `PLAY_JSON_KEY` (or `PLAY_JSON_KEY_PATH`), `FIREBASE_SERVICE_ACCOUNT` (or
`FIREBASE_SERVICE_ACCOUNT_PATH`).

## Agent skill

[`skills/store-assets`](skills/store-assets/SKILL.md) teaches a coding agent to plan, caption,
capture, review and upload store screenshots with this pipeline. Copy the folder into your agent's
skills directory (for example `.claude/skills/` in the app's repository).

## Development

Requires Ruby 3.2 or newer.

```bash
bundle install
bundle exec rake          # rubocop + rspec
```

Releases: bump `lib/fastlane/plugin/mobile_release/version.rb`, merge, then push a tag `vX.Y.Z`.
The release workflow checks the tag matches the gem version, publishes a GitHub Release and moves
the major tag (`v1`) that consumers pin.

## License

MIT
