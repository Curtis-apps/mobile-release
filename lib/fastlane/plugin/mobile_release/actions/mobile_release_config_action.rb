# frozen_string_literal: true

require "fastlane/action"
require_relative "../helper/config"

module Fastlane
  module Actions
    # Loads and validates the app's release.yml.
    #
    #   config = mobile_release_config                  # ./release.yml
    #   config = mobile_release_config(path: "app/release.yml")
    class MobileReleaseConfigAction < Action
      def self.run(params)
        Fastlane::MobileRelease::Config.load(params[:path])
      rescue Fastlane::MobileRelease::ConfigError => e
        UI.user_error!(e.message)
      end

      def self.description
        "Load and validate the app's release.yml"
      end

      def self.return_value
        "A Fastlane::MobileRelease::Config"
      end

      def self.available_options
        [
          FastlaneCore::ConfigItem.new(key: :path, env_name: "MOBILE_RELEASE_CONFIG",
                                       description: "Path to release.yml", default_value: "release.yml")
        ]
      end

      def self.authors
        ["mobile-release contributors"]
      end

      def self.is_supported?(_platform)
        true
      end
    end
  end
end
