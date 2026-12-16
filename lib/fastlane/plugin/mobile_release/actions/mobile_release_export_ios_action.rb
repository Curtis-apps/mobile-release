# frozen_string_literal: true

require "fastlane/action"
require_relative "../helper/config"
require_relative "../helper/credentials"
require_relative "../helper/shell"
require_relative "../helper/ios_export"
require_relative "../helper/manual_signing"

module Fastlane
  module Actions
    module SharedValues
      MOBILE_RELEASE_IPA_PATH = :MOBILE_RELEASE_IPA_PATH
    end

    # Exports a signed .xcarchive to an App Store .ipa with the App Store Connect API key.
    #
    #   mobile_release_export_ios(app: "example", archive_path: "build/ios/archive/Runner.xcarchive")
    class MobileReleaseExportIosAction < Action
      def self.run(params, exporter: Fastlane::MobileRelease::IosExport.new, env: ENV)
        config = Fastlane::MobileRelease::Config.load(params[:config_path])
        ios = config.app(params[:app]).ios
        UI.user_error!("#{config.path}: app '#{params[:app]}' has no ios section") unless ios

        signing = Fastlane::MobileRelease::ManualSigning.from_env(env)
        key = Fastlane::MobileRelease::Credentials.app_store_connect(env) unless signing
        ipa = exporter.export(archive: params[:archive_path], team_id: ios.team_id, key: key, signing: signing,
                              output_dir: params[:output_dir],
                              method: params[:destination] == "firebase" ? "release-testing" : "app-store-connect")
        Actions.lane_context[SharedValues::MOBILE_RELEASE_IPA_PATH] = ipa
        UI.success("Exported #{ipa}")
        ipa
      rescue Fastlane::MobileRelease::ConfigError, Fastlane::MobileRelease::CredentialsError,
             Fastlane::MobileRelease::ExportError, Fastlane::MobileRelease::SigningError, ArgumentError => e
        UI.user_error!(e.message)
      end

      def self.description
        "Export an archive for the App Store, signed with the App Store Connect API key"
      end

      def self.return_value
        "Path to the exported .ipa"
      end

      def self.output
        [["MOBILE_RELEASE_IPA_PATH", "Path to the exported .ipa"]]
      end

      def self.available_options
        [
          FastlaneCore::ConfigItem.new(key: :app, description: "App name in release.yml"),
          FastlaneCore::ConfigItem.new(key: :archive_path, description: "Signed .xcarchive to export"),
          FastlaneCore::ConfigItem.new(key: :destination, default_value: "testflight",
                                       description: "testflight (App Store export) or firebase (ad hoc export)"),
          FastlaneCore::ConfigItem.new(key: :output_dir, description: "Where the .ipa goes",
                                       default_value: "build/ios/ipa"),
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
