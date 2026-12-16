#!/usr/bin/env bash
# Signing material for iOS jobs on shared self-hosted Macs (one user, one login keychain
# list, one ~/Library/MobileDevice), run as `mobile-release signing install|cleanup`.
#
#   install   take the host signing lock, create a per-run keychain, import the distribution
#             certificate, install the provisioning profile, and export MR_IOS_PROFILE_PATH
#             (GITHUB_ENV) so the build signs manually
#   cleanup   (if: always()) undo all of it, release the lock
#
# Env for install: IOS_DISTRIBUTION_CERT_BASE64, IOS_P12_PASSWORD, IOS_PROVISIONING_PROFILE_BASE64
#                  (empty is an error); optional IOS_SIGNING_LOCK (path under $HOME)
#
# Why a lock: two runners importing the same Apple Distribution identity into two keychains
# make `codesign --sign "Apple Distribution"` ambiguous, and `security list-keychains -s` is a
# read-modify-write of one user-wide list. Signing jobs of one host therefore run one at a time.
# The default lock is the one the repository's older deploy workflow takes, so both exclude
# each other. State lives in $RUNNER_TEMP/ios-signing so cleanup works from a fresh step.
set -euo pipefail

state="${RUNNER_TEMP:?}/ios-signing"
lock="$HOME/${IOS_SIGNING_LOCK:-.cache/curtis-ci/ios-signing.lock}"
profiles_dir="$HOME/Library/MobileDevice/Provisioning Profiles"
owner="${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}-${GITHUB_JOB:-x}-${RUNNER_NAME:-local}"
stale_min=100
max_wait=5400

acquire_lock() {
  mkdir -p "$(dirname "$lock")"
  waited=0
  until mkdir "$lock" 2>/dev/null; do
    if [ -n "$(find "$lock" -maxdepth 0 -mmin +"$stale_min" 2>/dev/null)" ]; then
      echo "Removing stale iOS signing lock held by $(cat "$lock/owner" 2>/dev/null || echo unknown)"
      rm -rf "$lock"
      continue
    fi
    if [ "$waited" -ge "$max_wait" ]; then
      echo "::error::Waited ${max_wait}s for $lock (held by $(cat "$lock/owner" 2>/dev/null || echo unknown))"
      exit 1
    fi
    echo "iOS signing lock held by $(cat "$lock/owner" 2>/dev/null || echo unknown); waited ${waited}s"
    sleep 15
    waited=$((waited + 15))
  done
  echo "$owner" > "$lock/owner"
}

release_lock() {
  if [ -f "$lock/owner" ] && [ "$(cat "$lock/owner")" = "$owner" ]; then
    rm -rf "$lock"
  fi
}

list_keychains() {
  security list-keychains -d user | sed -E 's/^[[:space:]]*"(.*)"[[:space:]]*$/\1/'
}

drop_from_search_list() {
  # Rewrite the user list without the given keychain, keeping every other entry.
  target="$1"
  keep=()
  while IFS= read -r k; do
    [ -n "$k" ] && [ "$k" != "$target" ] && keep+=("$k")
  done < <(list_keychains)
  if [ ${#keep[@]} -gt 0 ]; then
    security list-keychains -d user -s "${keep[@]}"
  fi
}

case "${1:-}" in
  install)
    mkdir -p "$state"
    chmod 700 "$state"
    acquire_lock
    keychain="$RUNNER_TEMP/app-signing-${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}-${GITHUB_JOB:-x}.keychain-db"
    # Recorded first so cleanup undoes whatever part of install ran.
    printf '%s\n' "$keychain" > "$state/keychain"
    ls -1 "$profiles_dir" 2>/dev/null | sort > "$state/profiles.before" || : > "$state/profiles.before"
    mkdir -p "$profiles_dir"

    umask 077
    cert="$state/build_certificate.p12"
    profile="$state/profile.mobileprovision"
    printf '%s' "${IOS_DISTRIBUTION_CERT_BASE64:-}" | base64 --decode > "$cert"
    printf '%s' "${IOS_PROVISIONING_PROFILE_BASE64:-}" | base64 --decode > "$profile"
    [ -s "$cert" ] || { echo "::error::Decoded certificate is empty"; exit 1; }
    [ -s "$profile" ] || { echo "::error::The provisioning profile secret is empty"; exit 1; }

    kc_password=$(openssl rand -hex 24)
    security create-keychain -p "$kc_password" "$keychain"
    security set-keychain-settings -lut 21600 "$keychain"
    security unlock-keychain -p "$kc_password" "$keychain"
    security import "$cert" -P "${IOS_P12_PASSWORD:-}" -A -t cert -f pkcs12 -k "$keychain"
    security set-key-partition-list -S apple-tool:,apple: -s -k "$kc_password" "$keychain" >/dev/null
    rm -f "$cert"

    # Prepended to the existing list (login keychain stays), never replacing it.
    existing=()
    while IFS= read -r k; do existing+=("$k"); done < <(list_keychains)
    security list-keychains -d user -s "$keychain" "${existing[@]}"

    uuid=$(security cms -D -i "$profile" | plutil -extract UUID raw -o - -)
    cp "$profile" "$profiles_dir/$uuid.mobileprovision"
    rm -f "$profile"
    echo "MR_IOS_PROFILE_PATH=$profiles_dir/$uuid.mobileprovision" >> "${GITHUB_ENV:-/dev/null}"
    ;;
  cleanup)
    for kc in "$(cat "$state/keychain" 2>/dev/null || true)"; do
      [ -n "$kc" ] || continue
      drop_from_search_list "$kc" || true
      security delete-keychain "$kc" 2>/dev/null || true
      rm -f "$kc"
    done
    # Profiles this run added.
    if [ -f "$state/profiles.before" ] && [ -d "$profiles_dir" ]; then
      ls -1 "$profiles_dir" | sort | comm -13 "$state/profiles.before" - | while IFS= read -r f; do
        rm -f "$profiles_dir/$f"
      done
    fi
    rm -rf "$state"
    release_lock
    ;;
  *)
    echo "usage: ios_signing.sh install|cleanup" >&2
    exit 2
    ;;
esac
