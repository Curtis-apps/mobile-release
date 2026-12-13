# frozen_string_literal: true

require "fastlane/action"
require "fastlane/plugin/firebase_app_distribution"
require_relative "../helper/config"
require_relative "../helper/credentials"

module Fastlane
  module Actions
    # Sends a staging build (.ipa, .apk or .aab) to Firebase App Distribution, to the groups of
    # the environment in release.yml, with tester notes.
    #
    #   mobile_release_firebase(environment: "staging", file: "build/app.apk",
    #                           app_id: "1:123:android:abc", notes: "Build 2052 · main@1a2b3c4")
    #
    # The Firebase app id is not a secret but differs per environment and platform; pass it or set
    # FIREBASE_APP_ID. The service account comes from FIREBASE_SERVICE_ACCOUNT (JSON content).
    class MobileReleaseFirebaseAction < Action
      ARTIFACTS = { ".ipa" => :ios, ".apk" => :apk, ".aab" => :aab }.freeze

      def self.run(params, distributor: ->(options) { FirebaseAppDistributionAction.run(options) }, env: ENV)
        config = Fastlane::MobileRelease::Config.load(params[:config_path])
        environment = config.environment(params[:environment])
        distributor.call(distribution_options(params, environment, Fastlane::MobileRelease::Credentials.firebase_service_account(env)))
        UI.success("Sent #{File.basename(params[:file])} to Firebase (#{environment.firebase_groups.join(', ')})")
      rescue Fastlane::MobileRelease::ConfigError, Fastlane::MobileRelease::CredentialsError => e
        UI.user_error!(e.message)
      end

      def self.distribution_options(params, environment, service_account)
        file = params[:file]
        kind = ARTIFACTS[File.extname(file)]
        UI.user_error!("#{file}: Firebase takes an .ipa, .apk or .aab") unless kind
        UI.user_error!("#{file}: no such file") unless File.file?(file)
        if environment.firebase_groups.empty?
          UI.user_error!("environments.#{environment.name}.firebase.groups is empty: nobody would get the build")
        end

        artifact = if kind == :ios
                     { ipa_path: file }
                   else
                     { android_artifact_path: file,
                       android_artifact_type: kind.to_s.upcase }
                   end
        { app: params[:app_id], groups: environment.firebase_groups.join(","), release_notes: params[:notes],
          service_credentials_json_data: service_account }.merge(artifact)
      end

      def self.description
        "Send a staging build to Firebase App Distribution groups"
      end

      def self.available_options
        [
          FastlaneCore::ConfigItem.new(key: :environment, description: "Environment name in release.yml"),
          FastlaneCore::ConfigItem.new(key: :file, description: "The .ipa, .apk or .aab to send"),
          FastlaneCore::ConfigItem.new(key: :app_id, env_name: "FIREBASE_APP_ID",
                                       description: "Firebase app id of this platform and environment"),
          FastlaneCore::ConfigItem.new(key: :notes, optional: true, description: "Notes for testers"),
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
