# frozen_string_literal: true

require "fastlane/action"
require_relative "../helper/config"
require_relative "../helper/credentials"
require_relative "../helper/shell"
require_relative "../helper/manual_signing"
require_relative "../helper/adapters"
require_relative "../helper/hooks"
require_relative "mobile_release_build_number_action"

module Fastlane
  module Actions
    module SharedValues
      MOBILE_RELEASE_ARCHIVE_PATH = :MOBILE_RELEASE_ARCHIVE_PATH
      MOBILE_RELEASE_ANDROID_ARTIFACT_PATH = :MOBILE_RELEASE_ANDROID_ARTIFACT_PATH
    end

    # Builds one app for one environment with the adapter for release.yml's framework: a signed
    # .xcarchive on iOS, an .aab or .apk on Android.
    #
    #   mobile_release_build(platform: "ios", app: "example", environment: "production")
    #   mobile_release_build(platform: "android", app: "example", environment: "staging", format: "apk")
    #
    # The build number defaults to the one mobile_release_build_number computed.
    class MobileReleaseBuildAction < Action
      def self.run(params, adapter: nil, hooks: nil, env: ENV)
        config = Fastlane::MobileRelease::Config.load(params[:config_path])
        adapter ||= Fastlane::MobileRelease::Adapters.for(config)
        app = config.app_in(params[:app], params[:environment])
        environment = config.environment_for(params[:environment], params[:app])
        number = build_number(params)
        (hooks || Fastlane::MobileRelease::Hooks.new(config)).before_build(app: app, environment: environment,
                                                                           platform: params[:platform])
        if params[:platform] == "ios"
          ios(adapter, app, environment, number,
              env)
        else
          android(adapter, app, environment, number, params)
        end
      rescue Fastlane::MobileRelease::ConfigError, Fastlane::MobileRelease::CredentialsError,
             Fastlane::MobileRelease::BuildError, Fastlane::MobileRelease::SigningError => e
        UI.user_error!(e.message)
      end

      def self.ios(adapter, app, environment, number, env)
        signing = Fastlane::MobileRelease::ManualSigning.from_env(env)
        archive = adapter.archive_ios(app: app, environment: environment, build_number: number,
                                      key: signing ? nil : Fastlane::MobileRelease::Credentials.app_store_connect(env),
                                      signing: signing)
        Actions.lane_context[SharedValues::MOBILE_RELEASE_ARCHIVE_PATH] = archive
        UI.success("Archived #{archive}")
        archive
      end

      def self.android(adapter, app, environment, number, params)
        artifact = adapter.build_android(app: app, environment: environment, build_number: number,
                                         format: params[:format].to_sym)
        Actions.lane_context[SharedValues::MOBILE_RELEASE_ANDROID_ARTIFACT_PATH] = artifact
        UI.success("Built #{artifact}")
        artifact
      end

      def self.build_number(params)
        number = params[:build_number] || Actions.lane_context[SharedValues::MOBILE_RELEASE_BUILD_NUMBER]
        UI.user_error!("No build number: pass build_number or run mobile_release_build_number first") unless number
        number.to_i
      end

      def self.description
        "Build a signed iOS archive or an Android bundle/APK with the framework's adapter"
      end

      def self.return_value
        "Path to the .xcarchive, .aab or .apk"
      end

      def self.output
        [["MOBILE_RELEASE_ARCHIVE_PATH", "The signed .xcarchive"],
         ["MOBILE_RELEASE_ANDROID_ARTIFACT_PATH", "The .aab or .apk"]]
      end

      def self.available_options
        [
          FastlaneCore::ConfigItem.new(key: :platform, description: "ios or android",
                                       verify_block: proc { |v|
                                         UI.user_error!("platform: ios or android") unless %w[ios android].include?(v)
                                       }),
          FastlaneCore::ConfigItem.new(key: :app, description: "App name in release.yml"),
          FastlaneCore::ConfigItem.new(key: :environment, description: "Environment name in release.yml"),
          FastlaneCore::ConfigItem.new(key: :format, description: "Android: aab or apk", default_value: "aab",
                                       verify_block: proc { |v|
                                         UI.user_error!("format: aab or apk") unless %w[aab apk].include?(v)
                                       }),
          FastlaneCore::ConfigItem.new(key: :build_number, type: Integer, optional: true,
                                       description: "Build number (default: the computed one)"),
          FastlaneCore::ConfigItem.new(key: :config_path, env_name: "MOBILE_RELEASE_CONFIG",
                                       description: "Path to release.yml", default_value: "release.yml")
        ]
      end

      def self.authors
        ["mobile-release contributors"]
      end

      def self.is_supported?(platform)
        %i[ios android].include?(platform)
      end
    end
  end
end
