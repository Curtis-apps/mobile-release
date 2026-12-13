# frozen_string_literal: true

module Fastlane
  module MobileRelease
    # Fills store credentials missing from the environment from the macOS keychain, so a laptop
    # can keep them out of shell profiles: `security add-generic-password -s mobile-release
    # -a ASC_KEY_CONTENT -w "$(cat AuthKey.p8)"`. CI passes them as environment variables.
    module Secrets
      NAMES = %w[ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_CONTENT PLAY_JSON_KEY FIREBASE_SERVICE_ACCOUNT].freeze
      SERVICE = "mobile-release"

      module_function

      def with_keychain(env, shell: Shell.new, platform: RUBY_PLATFORM)
        filled = env.to_h.dup
        return filled unless platform.include?("darwin")

        NAMES.each do |name|
          next unless filled[name].to_s.strip.empty?

          result = shell.run(["security", "find-generic-password", "-s", SERVICE, "-a", name, "-w"])
          filled[name] = result.output.chomp if result.success? && !result.output.strip.empty?
        end
        filled
      end
    end
  end
end
