# frozen_string_literal: true

require "plist"

module Fastlane
  module MobileRelease
    class SigningError < StandardError; end

    # Manual iOS signing with a distribution certificate and one provisioning profile that
    # `mobile-release signing install` put on the machine (see scripts/ios_signing.sh). It is on
    # when MR_IOS_PROFILE_PATH names the installed profile; otherwise signing stays automatic
    # with the App Store Connect API key.
    #
    # Only the app target is switched to manual, as the project's own fastlane lanes did: the
    # settings never reach Pods or Swift packages, which a command-line override would.
    class ManualSigning
      IDENTITY = "Apple Distribution"

      attr_reader :name, :uuid, :bundle_id, :team_id

      def self.from_env(env, shell: Shell.new, applier: nil)
        path = env["MR_IOS_PROFILE_PATH"].to_s
        return nil if path.empty?

        new(path, shell: shell, applier: applier)
      end

      def initialize(profile_path, shell:, applier: nil)
        @shell = shell
        @applier = applier || method(:apply_with_fastlane)
        result = shell.run(["security", "cms", "-D", "-i", profile_path])
        raise SigningError, "cannot read the provisioning profile #{profile_path}" unless result.success?

        profile = Plist.parse_xml(result.output) || {}
        @name = profile["Name"]
        @uuid = profile["UUID"]
        @team_id = Array(profile["TeamIdentifier"]).first
        application = profile.dig("Entitlements", "application-identifier").to_s
        @bundle_id = application.sub(/\A#{Regexp.escape(@team_id.to_s)}\./, "")
        return unless [@name, @uuid, @team_id].any?(&:nil?) || @bundle_id.empty?

        raise SigningError, "#{profile_path} is missing its name, UUID, team or application identifier"
      end

      # Switches the project's app target to this profile for one build configuration.
      def apply(project:, configuration:, team_id:)
        if team_id && team_id != @team_id
          raise SigningError, "the profile belongs to team #{@team_id}, release.yml says #{team_id}"
        end

        @applier.call(project: project, configuration: configuration, team_id: @team_id,
                      profile_name: @name, identity: IDENTITY)
      end

      # The archive must carry the bundle id the profile was made for.
      def verify_archive!(archive)
        plist = Dir[File.join(archive, "Products", "Applications", "*.app", "Info.plist")].first
        raise SigningError, "#{archive} holds no application" unless plist

        result = @shell.run(["plutil", "-extract", "CFBundleIdentifier", "raw", "-o", "-", plist])
        found = result.output.strip
        return if result.success? && found == @bundle_id

        raise SigningError,
              "the archive is #{found.inspect} but the provisioning profile '#{@name}' is for #{@bundle_id}"
      end

      # Export options: this profile for this bundle id, signed by the installed certificate.
      def provisioning_profiles = { @bundle_id => @name }

      private

      def apply_with_fastlane(project:, configuration:, team_id:, profile_name:, identity:)
        require "fastlane/actions/update_code_signing_settings"
        klass = Fastlane::Actions::UpdateCodeSigningSettingsAction
        options = { use_automatic_signing: false, path: project, team_id: team_id,
                    build_configurations: [configuration], profile_name: profile_name,
                    code_sign_identity: identity }
        klass.run(FastlaneCore::Configuration.create(klass.available_options, options))
      end
    end
  end
end
