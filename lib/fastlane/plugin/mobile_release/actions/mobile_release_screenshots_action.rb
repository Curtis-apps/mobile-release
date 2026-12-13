# frozen_string_literal: true

require "fastlane/action"
require_relative "../helper/config"
require_relative "../helper/shell"
require_relative "../helper/adapters"
require_relative "../helper/screenshot_capture"

module Fastlane
  module Actions
    # Store screenshots, step by step.
    #
    #   mobile_release_screenshots(step: "capture", app: "example")   # raw images, every locale
    class MobileReleaseScreenshotsAction < Action
      STEPS = %w[capture].freeze

      def self.run(params, capture: nil)
        config = Fastlane::MobileRelease::Config.load(params[:config_path])
        platforms = params[:platform] == "all" ? platforms_of(config, params[:app]) : [params[:platform]]
        capture ||= Fastlane::MobileRelease::ScreenshotCapture.new(config, adapter: Fastlane::MobileRelease::Adapters.for(config))
        shots = capture.capture(app_name: params[:app], platforms: platforms, out: params[:raw_dir])
        shots.each do |platform, locales|
          UI.success("#{platform}: #{locales.map do |l, files|
            "#{l} #{files.size}"
          end.join(', ')}")
        end
        shots
      rescue Fastlane::MobileRelease::ConfigError, Fastlane::MobileRelease::BuildError => e
        UI.user_error!(e.message)
      end

      def self.platforms_of(config, app_name)
        app = config.app(app_name)
        %w[ios android].select { |p| app.public_send(p) }
      end

      def self.description
        "Capture store screenshots with Maestro on a simulator and an emulator, per locale"
      end

      def self.available_options
        [
          FastlaneCore::ConfigItem.new(key: :step, default_value: "capture",
                                       verify_block: proc { |v|
                                         UI.user_error!("step: #{STEPS.join(', ')}") unless STEPS.include?(v)
                                       },
                                       description: "capture"),
          FastlaneCore::ConfigItem.new(key: :app, description: "App name in release.yml"),
          FastlaneCore::ConfigItem.new(key: :platform, default_value: "all", description: "ios, android or all"),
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
