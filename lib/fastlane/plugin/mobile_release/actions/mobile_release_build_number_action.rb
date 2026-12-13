# frozen_string_literal: true

require "fastlane/action"
require_relative "../helper/config"
require_relative "../helper/credentials"
require_relative "../helper/build_number"

module Fastlane
  module Actions
    module SharedValues
      MOBILE_RELEASE_BUILD_NUMBER = :MOBILE_RELEASE_BUILD_NUMBER
    end

    # The build number for one app in one environment.
    #
    # MOBILE_RELEASE_BUILD_NUMBER wins when set: a release computes the number once and hands
    # it to both platform jobs, so a retried job never reads a different value.
    #
    #   mobile_release_build_number(app: "example", environment: "production")
    class MobileReleaseBuildNumberAction < Action
      def self.run(params, query: Fastlane::MobileRelease::BuildNumber::StoreQuery.new, env: ENV)
        number = pinned(env) || compute(params, query, env)
        Actions.lane_context[SharedValues::MOBILE_RELEASE_BUILD_NUMBER] = number
        UI.message("Build number: #{number}")
        number
      rescue Fastlane::MobileRelease::ConfigError, Fastlane::MobileRelease::CredentialsError => e
        UI.user_error!(e.message)
      end

      def self.pinned(env)
        value = env["MOBILE_RELEASE_BUILD_NUMBER"].to_s.strip
        return nil if value.empty?
        raise Fastlane::MobileRelease::ConfigError, "MOBILE_RELEASE_BUILD_NUMBER must be a positive integer" \
          unless value.match?(/\A[1-9]\d*\z/)

        value.to_i
      end

      def self.compute(params, query, env)
        config = Fastlane::MobileRelease::Config.load(params[:config_path])
        app = config.app_in(params[:app], params[:environment])
        environment = config.environment(params[:environment])
        testflight = environment.ios == "testflight" && app.ios
        play = environment.android == "play" && app.android
        return Fastlane::MobileRelease::BuildNumber.epoch_minutes unless testflight || play

        Fastlane::MobileRelease::BuildNumber.next_store(
          testflight: testflight ? query.latest_testflight(app.ios.bundle_id, asc_key(env)) : nil,
          play: if play
                  query.play_codes(app.android.package,
                                   Fastlane::MobileRelease::Credentials.play_json_key(env))
                else
                  []
                end
        )
      end

      def self.asc_key(env) = Fastlane::MobileRelease::Credentials.app_store_connect(env).fastlane_api_key

      def self.description
        "The next build number for an app, from the stores or minutes since epoch"
      end

      def self.return_value
        "The build number (Integer)"
      end

      def self.output
        [["MOBILE_RELEASE_BUILD_NUMBER", "The build number"]]
      end

      def self.available_options
        [
          FastlaneCore::ConfigItem.new(key: :app, description: "App name in release.yml"),
          FastlaneCore::ConfigItem.new(key: :environment, description: "Environment name in release.yml"),
          FastlaneCore::ConfigItem.new(key: :config_path, env_name: "MOBILE_RELEASE_CONFIG",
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
