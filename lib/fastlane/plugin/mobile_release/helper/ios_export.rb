# frozen_string_literal: true

require "tmpdir"
require "cgi"
require "fileutils"

module Fastlane
  module MobileRelease
    # Exports an .xcarchive for the App Store with an App Store Connect API key and automatic
    # signing: Apple manages the distribution certificate and the profiles, so the machine needs
    # no Apple account, no certificate and no profile (verified by the REL-0 spike).
    #
    # The archive must have been built signed (with the same key); an unsigned archive exports but
    # loses its entitlements.
    class IosExport
      def initialize(shell: Shell.new)
        @shell = shell
      end

      METHODS = %w[app-store-connect release-testing].freeze

      # method: app-store-connect (TestFlight, App Store) or release-testing (ad hoc, for
      # Firebase: only devices registered in the developer account can install it).
      def export(archive:, team_id:, key:, output_dir:, method: "app-store-connect", signing: nil)
        raise ArgumentError, "export method must be one of #{METHODS.join(', ')}" unless METHODS.include?(method)
        raise ArgumentError, "#{archive}: no such archive" unless File.directory?(archive)

        FileUtils.mkdir_p(output_dir)
        Dir.mktmpdir("export-options") do |dir|
          options = File.join(dir, "ExportOptions.plist")
          File.write(options, self.class.options_plist(team_id, method, signing))
          if signing
            run_export(self.class.manual_command(archive: archive, options: options, output_dir: output_dir))
          else
            key.with_key_file do |key_file|
              run_export(self.class.command(archive: archive, options: options,
                                            output_dir: output_dir, key: key, key_file: key_file))
            end
          end
        end
        ipa = Dir[File.join(output_dir, "*.ipa")].max_by { |f| File.mtime(f) }
        raise ExportError, "export finished but no .ipa in #{output_dir}" unless ipa

        ipa
      end

      # Manual signing: no API key and no provisioning updates, the profile is already installed.
      def self.manual_command(archive:, options:, output_dir:)
        ["xcodebuild", "-exportArchive", "-archivePath", archive, "-exportOptionsPlist", options,
         "-exportPath", output_dir]
      end

      def self.command(archive:, options:, output_dir:, key:, key_file:)
        ["xcodebuild", "-exportArchive",
         "-archivePath", archive,
         "-exportOptionsPlist", options,
         "-exportPath", output_dir,
         "-allowProvisioningUpdates",
         "-authenticationKeyPath", key_file,
         "-authenticationKeyID", key.key_id,
         "-authenticationKeyIssuerID", key.issuer_id]
      end

      def self.options_plist(team_id, method = "app-store-connect", signing = nil)
        return manual_options_plist(team_id, method, signing) if signing

        <<~PLIST
          <?xml version="1.0" encoding="UTF-8"?>
          <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
          <plist version="1.0">
          <dict>
            <key>method</key><string>#{method}</string>
            <key>teamID</key><string>#{team_id}</string>
            <key>signingStyle</key><string>automatic</string>
            <key>uploadSymbols</key><#{method == 'app-store-connect'}/>
            <key>manageAppVersionAndBuildNumber</key><false/>
          </dict>
          </plist>
        PLIST
      end

      def self.manual_options_plist(team_id, method, signing)
        profiles = signing.provisioning_profiles.map do |bundle_id, name|
          "<key>#{CGI.escapeHTML(bundle_id)}</key><string>#{CGI.escapeHTML(name)}</string>"
        end.join
        <<~PLIST
          <?xml version="1.0" encoding="UTF-8"?>
          <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
          <plist version="1.0">
          <dict>
            <key>method</key><string>#{method}</string>
            <key>teamID</key><string>#{team_id}</string>
            <key>signingStyle</key><string>manual</string>
            <key>provisioningProfiles</key><dict>#{profiles}</dict>
            <key>uploadSymbols</key><#{method == 'app-store-connect'}/>
            <key>manageAppVersionAndBuildNumber</key><false/>
          </dict>
          </plist>
        PLIST
      end

      private

      def run_export(command)
        result = @shell.run_with_retry(command)
        raise ExportError, "xcodebuild -exportArchive failed:\n#{tail(result.output)}" unless result.success?
      end

      def tail(output) = output.lines.last(40).join
    end

    class ExportError < StandardError; end
  end
end
