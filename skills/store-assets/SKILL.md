---
name: store-assets
description: Plan, caption, capture and review App Store and Google Play screenshots with mobile-release. Use when an app's store screenshots need to be created, refreshed, localised or reviewed, when a release pull request carries a screenshot gallery, or when asked which screens to show and what the captions should say.
---

# Store screenshots with mobile-release

Store screenshots sell the app in search results and on the product page, where most people see
only the first two or three, small. This skill turns the app's real screens into that set with the
`mobile-release` pipeline: Maestro captures, an HTML template composes, the release pull request
shows a before/after gallery, and the stores' own checksum sync uploads only what changed. No paid
service is involved.

## 1. Plan the story before capturing anything

Read the app (its screens, `store/<app>/<locale>/description.txt`, recent release notes) and write
the plan into the pull request description or a scratch file first.

- **One visible benefit per screenshot.** Name the benefit, then the screen that proves it. A
  benefit is what the user gets ("Know when every plant needs water"), not the feature's name
  ("Moisture dashboard").
- **Order is a story.** First the clearest payoff, then the action that produces it, then the
  features that support it. The first two screenshots must make sense on their own.
- **3 to 7 screenshots.** Fewer than 3 looks unfinished; more than 7 is rarely seen.
- **Only what ships.** Every screenshot shows a screen that exists in this release, on the app's
  fixed demo data. Never mock a screen.

## 2. Write the captions

Captions live in `store/<app>/<locale>/screenshots.yml`, one line per screenshot, keyed by the
Maestro screenshot name:

```yaml
01_dashboard: Know when every plant needs water
02_threshold: Set it once, it waters on its own
03_history: See every watering, even the ones you missed
```

- Short and concrete: at most about 40 characters, a verb or a result, no full stop.
- The caption claims exactly what the screen beside it proves.
- Same tone and length across the set.
- Write the primary locale first, then translate. Check each translation for length (German and
  Spanish run longer), line breaks, right-to-left scripts, currencies and units, and that the
  caption still matches the words on the localised screen.

## 3. Capture

Each screenshot is a Maestro flow in the app repo (`maestro/store/NN_name.yaml`, see
`examples/flutter/maestro/store/`). The number orders the set in both stores. Flows wait for the
screen with `assertVisible` before `takeScreenshot: NN_name` (a relative name: Maestro writes only
inside its own output folder). The app runs in the `screenshots` environment of `release.yml`, on
fixed demo data, so every run shows the same thing.

```bash
bundle exec mobile-release screenshots capture --app example        # every locale, iOS and Android
```

Flutter apps can use `screenshots.driver: entrypoint` instead (a screenshots entry point that
walks through the screens itself); see `docs/adoption.md`.

## 4. Compose and look at the result

```bash
bundle exec mobile-release screenshots compose --app example
```

This renders `store/<app>/screenshots/` at each store's size (iPhone 6.9" 1320×2868, Android phone
1080×1920, and Google Play's 1024×500 feature graphic from the listing's name and subtitle) with
the accent colour from `release.yml`.

Open the images at the size people see them, small, not only full size:

- Is the caption readable at thumbnail size, and does the screen still show the benefit?
- Does any capture show a placeholder, an empty state, a debug banner, a spinner, a cut-off
  keyboard or a system dialog?
- In every locale: does the text fit, and does it match the screen?

Fix the flow or the demo data rather than the image.

## 5. Review in the release pull request

`mobile-release prepare --app example --bump minor --screenshots` regenerates the images and puts
a before/after gallery in the release pull request (`mobile-release screenshots gallery` prints the
same Markdown for any branch). Reviewers approve the screenshots by approving that pull request.

## 6. Upload

```bash
bundle exec mobile-release screenshots upload --app example --platform all
```

deliver (`sync_screenshots`) and supply (`sync_image_upload`) compare each image with the store's
and upload only those that differ; an unchanged set uploads nothing. The App Store version must be
editable (not in review).

## Store requirements

Check the stores' own pages before changing sizes or counts:
[Apple screenshot guidance](https://developer.apple.com/help/app-review/guideline-reference/2-3-3-screenshots/),
[App Store Connect screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/),
[Google Play preview assets](https://support.google.com/googleplay/android-developer/answer/9866151).
Apple's screenshots must show the app in use; explanatory captions are allowed. Google Play
screenshots must show the experience on the device they are for.

## Credits

The planning and captioning guidance is adapted from
[app-launch-skill](https://github.com/ynnickw/app-launch-skill), MIT License,
Copyright (c) 2026 Parth Jadhav. That notice applies to the adapted guidance; the rest of this
skill is part of mobile-release under its own MIT License.
