# frozen_string_literal: true

require "fastlane/action"
require_relative "../helper/config"
require_relative "../helper/credentials"
require_relative "../helper/shell"
require_relative "../helper/play_upload"

module Fastlane
  module Actions
    # Uploads a signed .aab to the Google Play track in release.yml (or the one given), with
    # release notes per locale, at the configured staged-rollout fraction.
    #
    #   mobile_release_play(app: "example", aab: "build/app/outputs/bundle/release/app-release.aab",
    #                       release_notes: { "en-US" => "Faster sync." })
    class MobileReleasePlayAction < Action
      def self.run(params, uploader: Fastlane::MobileRelease::PlayUpload.new, env: ENV)
        config = Fastlane::MobileRelease::Config.load(params[:config_path])
        app = params[:environment] ? config.app_in(params[:app], params[:environment]) : config.app(params[:app])
        android = app.android
        UI.user_error!("#{config.path}: app '#{params[:app]}' has no android section") unless android

        track = params[:track] || config.play_track
        uploader.upload(aab: params[:aab], package: android.package, track: track,
                        json_key: Fastlane::MobileRelease::Credentials.play_json_key(env),
                        notes: params[:release_notes] || {}, rollout: config.play_rollout)
        UI.success("Uploaded #{File.basename(params[:aab])} to the #{track} track of #{android.package}")
      rescue Fastlane::MobileRelease::ConfigError, Fastlane::MobileRelease::CredentialsError,
             Fastlane::MobileRelease::PlayUploadError => e
        UI.user_error!(e.message)
      end

      def self.description
        "Upload a signed app bundle to a Google Play track with release notes"
      end

      def self.available_options
        [
          FastlaneCore::ConfigItem.new(key: :app, description: "App name in release.yml"),
          FastlaneCore::ConfigItem.new(key: :aab, description: "The signed .aab to upload"),
          FastlaneCore::ConfigItem.new(key: :release_notes, type: Hash, optional: true,
                                       description: "Release notes per locale, e.g. { \"en-US\" => \"...\" }"),
          FastlaneCore::ConfigItem.new(key: :environment, optional: true,
                                       description: "Environment in release.yml (applies its id_suffix)"),
          FastlaneCore::ConfigItem.new(key: :track, optional: true,
                                       description: "Play track (default: play.track in release.yml)"),
          FastlaneCore::ConfigItem.new(key: :config_path, env_name: "MOBILE_RELEASE_CONFIG",
                                       description: "Path to release.yml", default_value: "release.yml")
        ]
      end

      def self.authors
        ["mobile-release contributors"]
      end

      def self.is_supported?(platform)
        platform == :android
      end
    end
  end
end
