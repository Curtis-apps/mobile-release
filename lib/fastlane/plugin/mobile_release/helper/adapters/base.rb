# frozen_string_literal: true

module Fastlane
  module MobileRelease
    class BuildError < StandardError; end

    module Adapters
      # What every framework adapter does: a signed iOS archive and an Android bundle or APK,
      # with the build number and the environment's config. Everything after that is shared.
      class Base
        def initialize(config, shell: Shell.new, root: Dir.pwd)
          @config = config
          @shell = shell
          @root = root
        end

        # Signed .xcarchive. Signing is automatic with the App Store Connect API key, so the
        # machine needs no certificate or profile; an unsigned archive would lose its
        # entitlements at export (REL-0 spike). With `signing` (a ManualSigning) the
        # certificate and profile already installed on the machine sign it instead.
        def archive_ios(app:, environment:, build_number:, key:, signing: nil)
          raise NotImplementedError
        end

        # .aab (format :aab) or .apk (format :apk).
        def build_android(app:, environment:, build_number:, format:)
          raise NotImplementedError
        end

        # An unsigned debug build to install on a simulator (.app) or an emulator (.apk), for
        # screenshots.
        def debug_build(platform:, app:, environment:)
          raise NotImplementedError
        end

        protected

        attr_reader :config, :shell, :root

        def xcodebuild_archive(container:, scheme:, configuration:, archive_path:, team_id:, key:, settings: [],
                               signing: nil)
          command = ["xcodebuild", "archive", *container, "-scheme", scheme, "-configuration", configuration,
                     "-destination", "generic/platform=iOS", "-archivePath", archive_path]
          if signing
            # The project already carries the manual settings (ManualSigning#apply): nothing is
            # overridden on the command line and no Apple account is contacted.
            run!([*command, *settings])
          else
            automatic_archive(command, team_id, key, settings)
          end
          unless File.directory?(archive_path)
            raise BuildError, "xcodebuild reported success but #{archive_path} is missing"
          end

          verify_signing(signing, archive_path)
          archive_path
        end

        def automatic_archive(command, team_id, key, settings)
          key.with_key_file do |key_file|
            run!([*command, "-allowProvisioningUpdates",
                  "-authenticationKeyPath", key_file, "-authenticationKeyID", key.key_id,
                  "-authenticationKeyIssuerID", key.issuer_id,
                  # Overrides a project set up for manual signing (a fixed profile and the
                  # Apple Distribution identity) so the archive signs automatically.
                  "CODE_SIGN_STYLE=Automatic", "DEVELOPMENT_TEAM=#{team_id}", "PROVISIONING_PROFILE_SPECIFIER=",
                  "PROVISIONING_PROFILE=", "CODE_SIGN_IDENTITY=Apple Development", *settings], retrying: true)
          end
        end

        def verify_signing(signing, archive_path)
          signing&.verify_archive!(archive_path)
        rescue SigningError => e
          raise BuildError, e.message
        end

        def run!(command, retrying: false)
          result = retrying ? shell.run_with_retry(command) : shell.run(command)
          return result if result.success?

          raise BuildError, "#{command.first(3).join(' ')} failed:\n#{result.output.lines.last(40).join}"
        end

        def path(*parts) = File.join(root, *parts)

        def newest(pattern, what)
          found = Dir[path(pattern)].max_by { |f| File.mtime(f) }
          raise BuildError, "build finished but no #{what} matches #{pattern}" unless found

          found
        end

        def require_platform(app, platform)
          return app.public_send(platform) if app.public_send(platform)

          raise BuildError, "#{config.path}: app '#{app.name}' has no #{platform} section"
        end
      end
    end
  end
end
