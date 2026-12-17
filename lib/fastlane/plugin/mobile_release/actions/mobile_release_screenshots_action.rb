# frozen_string_literal: true

require "fastlane/action"
require_relative "../helper/config"
require_relative "../helper/shell"
require_relative "../helper/adapters"
require_relative "../helper/listing"
require_relative "../helper/hooks"
require_relative "../helper/entrypoint_driver"
require_relative "../helper/screenshot_capture"
require_relative "../helper/screenshot_composer"
require_relative "../helper/credentials"
require_relative "../helper/version_file"

module Fastlane
  module Actions
    # Store screenshots, step by step.
    #
    #   mobile_release_screenshots(step: "capture", app: "example")   # raw images, every locale
    #   mobile_release_screenshots(step: "compose", app: "example")   # store images from the raw ones
    #   mobile_release_screenshots(step: "all", app: "example")
    #   mobile_release_screenshots(step: "upload", app: "example")    # only images the store lacks
    class MobileReleaseScreenshotsAction < Action
      STEPS = %w[capture compose all upload].freeze

      def self.run(params, capture: nil, composer: nil, uploader: nil, env: ENV)
        config = Fastlane::MobileRelease::Config.load(params[:config_path])
        platforms = params[:platform] == "all" ? platforms_of(config, params[:app]) : [params[:platform]]
        return upload(config, params, platforms, uploader || default_uploader, env) if params[:step] == "upload"

        produce(config, params, platforms, capture, composer)
      rescue Fastlane::MobileRelease::ConfigError, Fastlane::MobileRelease::BuildError,
             Fastlane::MobileRelease::CredentialsError => e
        UI.user_error!(e.message)
      end

      def self.produce(config, params, platforms, capture, composer)
        raw = if params[:step] == "compose"
                existing_raw(params[:raw_dir], platforms)
              else
                capture_raw(config, params, platforms, capture)
              end
        return raw if params[:step] == "capture"

        written = (composer || composer_for(config, params[:app])).compose(raw)
        UI.success("Composed #{written.size} store images")
        written
      end

      # deliver and supply compare each image with the store's (checksums) and upload only the
      # ones that differ, so an unchanged set uploads nothing.
      def self.upload(config, params, platforms, uploader, env)
        app = config.app(params[:app])
        root = File.join(File.dirname(File.expand_path(config.path)), "store", params[:app], "screenshots")
        platforms.each do |platform|
          options = platform == "ios" ? ios_upload(app, root, params, config, env) : android_upload(app, root, env)
          uploader.call(platform, options)
          UI.success("#{platform}: screenshots synced")
        end
      end

      def self.ios_upload(app, root, params, config, env)
        { api_key: Fastlane::MobileRelease::Credentials.app_store_connect(env).fastlane_api_key,
          app_identifier: app.ios.bundle_id,
          app_version: params[:version] || Fastlane::MobileRelease::VersionFile.new(config).current,
          screenshots_path: File.join(root, "ios"), skip_binary_upload: true, skip_metadata: true,
          skip_screenshots: false, sync_screenshots: true, overwrite_screenshots: false, submit_for_review: false,
          automatic_release: false, run_precheck_before_submit: false, force: true }
      end

      def self.android_upload(app, root, env)
        { package_name: app.android.package, json_key_data: Fastlane::MobileRelease::Credentials.play_json_key(env),
          metadata_path: File.join(root, "android"), skip_upload_apk: true, skip_upload_aab: true,
          skip_upload_metadata: true, skip_upload_changelogs: true, skip_upload_images: false,
          skip_upload_screenshots: false, sync_image_upload: true }
      end

      def self.default_uploader
        lambda do |platform, options|
          Fastlane::MobileRelease::FastlaneRun.call(platform == "ios" ? DeliverAction : UploadToPlayStoreAction,
                                                    options)
        end
      end

      def self.capture_raw(config, params, platforms, capture)
        capture ||= Fastlane::MobileRelease::ScreenshotCapture.new(config,
                                                                   adapter: Fastlane::MobileRelease::Adapters.for(config))
        shots = capture.capture(app_name: params[:app], platforms: platforms, out: params[:raw_dir])
        shots.each do |platform, locales|
          UI.success("#{platform}: #{locales.map { |locale, files| "#{locale} #{files.size}" }.join(', ')}")
        end
        shots
      end

      # Raw images captured earlier: <raw_dir>/<platform>/<locale>/*.png.
      def self.existing_raw(raw_dir, platforms)
        platforms.to_h do |platform|
          locales = Dir[File.join(raw_dir, platform, "*/")].to_h do |dir|
            [File.basename(dir), Dir[File.join(dir, "*.png")]]
          end
          if locales.empty?
            UI.user_error!("no raw screenshots in #{File.join(raw_dir,
                                                              platform)}: run the capture step first")
          end
          [platform, locales]
        end
      end

      def self.composer_for(config, app_name)
        Fastlane::MobileRelease::ScreenshotComposer.new(
          listing_dir: File.join(File.dirname(File.expand_path(config.path)), "store", app_name),
          accent: config.app(app_name).accent || config.screenshots&.accent || "#0064F7"
        )
      end

      def self.platforms_of(config, app_name)
        app = config.app(app_name)
        %w[ios android].select { |p| app.public_send(p) }
      end

      def self.description
        "Capture store screenshots with Maestro and compose them for both stores"
      end

      def self.available_options
        [
          FastlaneCore::ConfigItem.new(key: :step, default_value: "all", description: "capture, compose, all or upload",
                                       verify_block: proc { |v|
                                         UI.user_error!("step: #{STEPS.join(', ')}") unless STEPS.include?(v)
                                       }),
          FastlaneCore::ConfigItem.new(key: :app, description: "App name in release.yml"),
          FastlaneCore::ConfigItem.new(key: :platform, default_value: "all", description: "ios, android or all"),
          FastlaneCore::ConfigItem.new(key: :version, optional: true,
                                       description: "upload, iOS: App Store version (default: the project's)"),
          FastlaneCore::ConfigItem.new(key: :raw_dir, default_value: "build/screenshots/raw",
                                       description: "Where raw captures go"),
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
