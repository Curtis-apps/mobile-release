# frozen_string_literal: true

require "fastlane/action"
require_relative "../helper/config"
require_relative "../helper/credentials"
require_relative "mobile_release_export_ios_action"

module Fastlane
  module Actions
    # Uploads an .ipa to TestFlight, waits until App Store Connect has processed it (so a
    # rejected build fails the release instead of disappearing silently), then distributes it to
    # the groups in release.yml with "What to test".
    #
    #   mobile_release_testflight(app: "example", ipa: "build/ios/ipa/App.ipa", changelog: notes)
    #
    # Builds sent to external groups go through Beta App Review before testers get them.
    class MobileReleaseTestflightAction < Action
      def self.run(params, env: ENV)
        config = Fastlane::MobileRelease::Config.load(params[:config_path])
        ios = (params[:environment] ? config.app_in(params[:app], params[:environment]) : config.app(params[:app])).ios
        UI.user_error!("#{config.path}: app '#{params[:app]}' has no ios section") unless ios

        Fastlane::MobileRelease::FastlaneRun.call(
          UploadToTestflightAction,
          upload_options(params, ios, config.testflight_groups,
                         Fastlane::MobileRelease::Credentials.app_store_connect(env))
        )
      rescue Fastlane::MobileRelease::ConfigError, Fastlane::MobileRelease::CredentialsError => e
        UI.user_error!(e.message)
      end

      def self.upload_options(params, ios, groups, key)
        options = {
          api_key: key.fastlane_api_key,
          ipa: params[:ipa] || Actions.lane_context[SharedValues::MOBILE_RELEASE_IPA_PATH],
          app_identifier: ios.bundle_id,
          skip_waiting_for_build_processing: false,
          wait_processing_timeout_duration: params[:processing_timeout],
          changelog: params[:changelog]
        }
        return options.merge(skip_submission: true) if groups.empty?

        options.merge(distribute_external: true, groups: groups, notify_external_testers: true)
      end

      def self.description
        "Upload to TestFlight, wait for processing and distribute to the configured groups"
      end

      def self.available_options
        [
          FastlaneCore::ConfigItem.new(key: :app, description: "App name in release.yml"),
          FastlaneCore::ConfigItem.new(key: :ipa, optional: true,
                                       description: "The .ipa to upload (default: the last exported one)"),
          FastlaneCore::ConfigItem.new(key: :environment, optional: true,
                                       description: "Environment in release.yml (applies its id_suffix)"),
          FastlaneCore::ConfigItem.new(key: :changelog, description: "\"What to test\" for testers",
                                       optional: true),
          FastlaneCore::ConfigItem.new(key: :processing_timeout, type: Integer,
                                       description: "Seconds to wait for App Store Connect processing",
                                       default_value: 3600),
          FastlaneCore::ConfigItem.new(key: :config_path, env_name: "MOBILE_RELEASE_CONFIG",
                                       description: "Path to release.yml", default_value: "release.yml")
        ]
      end

      def self.authors
        ["mobile-release contributors"]
      end

      def self.is_supported?(platform)
        platform == :ios
      end
    end
  end
end
