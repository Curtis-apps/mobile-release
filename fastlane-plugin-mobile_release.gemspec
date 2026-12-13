# frozen_string_literal: true

require_relative "lib/fastlane/plugin/mobile_release/version"

Gem::Specification.new do |spec|
  spec.name = "fastlane-plugin-mobile_release"
  spec.version = Fastlane::MobileRelease::VERSION
  spec.summary = "Build, sign and ship Flutter and Compose Multiplatform apps to the stores"
  spec.description = "One release pipeline for mobile apps: framework adapters, signing with an " \
                     "App Store Connect API key, TestFlight, Google Play and Firebase uploads, and " \
                     "store listing, release notes and screenshots kept as code."
  spec.license = "MIT"
  spec.authors = ["mobile-release contributors"]
  spec.homepage = "https://github.com/OWNER/mobile-release"
  spec.required_ruby_version = ">= 3.2"
  spec.files = Dir["lib/**/*", "exe/*", "skills/**/*", "README.md", "LICENSE"]
  spec.bindir = "exe"
  spec.executables = ["mobile-release"]
  spec.require_paths = ["lib"]
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.add_dependency "anthropic", ">= 2.20", "< 3"
  spec.add_dependency "fastlane", ">= 2.225", "< 3"
  spec.add_dependency "fastlane-plugin-firebase_app_distribution", ">= 1.0", "< 2"
end
