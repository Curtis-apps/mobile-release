# frozen_string_literal: true

require "fastlane/plugin/mobile_release/version"

module Fastlane
  # Shared release lanes for Flutter and Compose Multiplatform apps.
  module MobileRelease
    # Every action and helper under this directory, so fastlane finds the
    # plugin's actions without listing them by hand.
    def self.all_classes
      Dir[File.expand_path("**/{actions,helper}/*.rb", File.dirname(__FILE__))]
    end
  end
end

Fastlane::MobileRelease.all_classes.each { |file| require file }
