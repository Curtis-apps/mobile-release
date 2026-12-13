# frozen_string_literal: true

require "fastlane/action"
require_relative "../helper/config"
require_relative "../helper/credentials"
require_relative "../helper/listing"
require_relative "../helper/listing_sync"
require_relative "../helper/version_file"

module Fastlane
  module Actions
    # Syncs store/<app>/ to the App Store and Google Play, uploading only when a text differs from
    # what the store shows.
    #
    #   mobile_release_listing(platform: "ios", app: "example")            # version from the project
    #   mobile_release_listing(platform: "android", app: "example")
    class MobileReleaseListingAction < Action
      def self.run(params, sync: Fastlane::MobileRelease::ListingSync.new, env: ENV)
        config = Fastlane::MobileRelease::Config.load(params[:config_path])
        app = config.app(params[:app])
        listing = Fastlane::MobileRelease::Listing.load(File.dirname(File.expand_path(config.path)), params[:app])
        result = if params[:platform] == "ios"
                   ios(sync, listing, app, config, params,
                       env)
                 else
                   android(sync, listing, app, env)
                 end
        report(result)
        result
      rescue Fastlane::MobileRelease::ConfigError, Fastlane::MobileRelease::CredentialsError,
             Fastlane::MobileRelease::ListingError, Fastlane::MobileRelease::BuildError => e
        UI.user_error!(e.message)
      end

      def self.ios(sync, listing, app, version:, env:)
        UI.user_error!("app '#{app.name}' has no ios section") unless app.ios
        sync.sync_ios(listing, bundle_id: app.ios.bundle_id, version: version,
                               key: Fastlane::MobileRelease::Credentials.app_store_connect(env), env: env)
      end

      def self.android(sync, listing, app, env)
        UI.user_error!("app '#{app.name}' has no android section") unless app.android
        sync.sync_android(listing, package: app.android.package,
                                   json_key: Fastlane::MobileRelease::Credentials.play_json_key(env))
      end

      def self.report(result)
        if result.uploaded?
          UI.success("#{result.platform}: uploaded the listing (#{result.changes.join(', ')})")
        else
          UI.message("#{result.platform}: listing unchanged, nothing uploaded")
        end
      end

      def self.description
        "Sync store/<app>/ to the App Store or Google Play, only when it changed"
      end

      def self.available_options
        [
          FastlaneCore::ConfigItem.new(key: :platform, description: "ios or android"),
          FastlaneCore::ConfigItem.new(key: :app, description: "App name in release.yml"),
          FastlaneCore::ConfigItem.new(key: :version, optional: true,
                                       description: "iOS: App Store version (default: pubspec.yaml or release.yml)"),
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
