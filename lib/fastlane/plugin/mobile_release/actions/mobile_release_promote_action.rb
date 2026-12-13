# frozen_string_literal: true

require "fastlane/action"
require_relative "../helper/config"
require_relative "../helper/credentials"

module Fastlane
  module Actions
    # The production step, run only after a person approves it (the promote workflow sits behind a
    # GitHub environment with required reviewers).
    #
    #   mobile_release_promote(platform: "android", app: "example", from: "internal", rollout: 0.1)
    #   mobile_release_promote(platform: "ios", app: "example", version: "1.4.0", build_number: 2052)
    #
    # Android moves the latest release of a track to production (staged when rollout < 1). iOS
    # submits an existing build for App Store review; release after approval stays manual.
    class MobileReleasePromoteAction < Action
      def self.run(params, play: ->(o) { UploadToPlayStoreAction.run(o) }, deliver: ->(o) { DeliverAction.run(o) },
                   env: ENV)
        config = Fastlane::MobileRelease::Config.load(params[:config_path])
        app = config.app(params[:app])
        if params[:platform] == "android"
          play.call(android_options(params, app, config, env))
        else
          deliver.call(ios_options(params, app, env))
        end
      rescue Fastlane::MobileRelease::ConfigError, Fastlane::MobileRelease::CredentialsError => e
        UI.user_error!(e.message)
      end

      def self.android_options(params, app, config, env)
        UI.user_error!("app '#{app.name}' has no android section") unless app.android
        rollout = params[:rollout] || config.play_rollout
        options = { package_name: app.android.package,
                    json_key_data: Fastlane::MobileRelease::Credentials.play_json_key(env),
                    track: params[:from] || config.play_track, track_promote_to: "production",
                    skip_upload_aab: true, skip_upload_apk: true, skip_upload_metadata: true,
                    skip_upload_changelogs: true, skip_upload_images: true, skip_upload_screenshots: true }
        return options.merge(track_promote_release_status: "completed") if rollout.nil? || rollout >= 1

        options.merge(track_promote_release_status: "inProgress", rollout: rollout.to_s)
      end

      def self.ios_options(params, app, env)
        UI.user_error!("app '#{app.name}' has no ios section") unless app.ios
        UI.user_error!("iOS submission needs version and build_number") unless params[:version] && params[:build_number]

        { api_key: Fastlane::MobileRelease::Credentials.app_store_connect(env).fastlane_api_key,
          app_identifier: app.ios.bundle_id, app_version: params[:version], build_number: params[:build_number].to_s,
          skip_binary_upload: true, skip_metadata: true, skip_screenshots: true, submit_for_review: true,
          automatic_release: false, run_precheck_before_submit: false, force: true,
          submission_information: { add_id_info_uses_idfa: false } }
      end

      def self.description
        "Promote a Play track to production, or submit an iOS build for App Store review"
      end

      def self.available_options
        [
          FastlaneCore::ConfigItem.new(key: :platform, description: "ios or android"),
          FastlaneCore::ConfigItem.new(key: :app, description: "App name in release.yml"),
          FastlaneCore::ConfigItem.new(key: :from, optional: true, description: "Android: track to promote"),
          FastlaneCore::ConfigItem.new(key: :rollout, type: Float, optional: true,
                                       description: "Android: fraction of users (default play.rollout, else 1)"),
          FastlaneCore::ConfigItem.new(key: :version, optional: true, description: "iOS: App Store version"),
          FastlaneCore::ConfigItem.new(key: :build_number, optional: true, description: "iOS: build to submit"),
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
