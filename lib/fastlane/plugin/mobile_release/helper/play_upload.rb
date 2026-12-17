# frozen_string_literal: true

require "tmpdir"
require "fileutils"

module Fastlane
  module MobileRelease
    class PlayUploadError < StandardError; end

    # Uploads an Android App Bundle to a Google Play track with release notes per locale.
    class PlayUpload
      NOTES_LIMIT = 500

      def initialize(shell: Shell.new, uploader: lambda { |options|
        FastlaneRun.call(Fastlane::Actions::UploadToPlayStoreAction, options)
      })
        @shell = shell
        @uploader = uploader
      end

      # notes: { "en-US" => "text", ... }; rollout: nil (full) or a fraction in (0, 1).
      def upload(aab:, package:, track:, json_key:, notes: {}, rollout: nil)
        raise PlayUploadError, "#{aab}: no such bundle" unless File.file?(aab)

        check_signed(aab)
        check_notes(notes)
        Dir.mktmpdir("play-metadata") do |metadata|
          write_notes(metadata, notes)
          @uploader.call(options(aab: aab, package: package, track: track, json_key: json_key,
                                 metadata: metadata, notes: notes, rollout: rollout))
        end
      end

      # Gradle signs with the debug key when the release signing config is incomplete; Play
      # rejects that bundle only after the upload, so refuse it here.
      def check_signed(aab)
        result = @shell.run(["keytool", "-printcert", "-jarfile", aab])
        raise PlayUploadError, "#{aab} is not signed" if !result.success? || result.output.include?("Not a signed jar")
        return unless result.output.include?("CN=Android Debug")

        raise PlayUploadError,
              "#{aab} is signed with the Android debug key"
      end

      def check_notes(notes)
        long = notes.select { |_, text| text.to_s.length > NOTES_LIMIT }
        return if long.empty?

        details = long.map { |locale, text| "#{locale} has #{text.length}" }.join(", ")
        raise PlayUploadError, "Google Play release notes are limited to #{NOTES_LIMIT} characters: #{details}"
      end

      private

      # supply reads <locale>/changelogs/default.txt when there is no file for the version code.
      def write_notes(metadata, notes)
        notes.each do |locale, text|
          dir = File.join(metadata, locale, "changelogs")
          FileUtils.mkdir_p(dir)
          File.write(File.join(dir, "default.txt"), text)
        end
      end

      def options(aab:, package:, track:, json_key:, metadata:, notes:, rollout:)
        options = {
          package_name: package, json_key_data: json_key, track: track, aab: aab,
          metadata_path: metadata, skip_upload_apk: true, skip_upload_metadata: true,
          skip_upload_images: true, skip_upload_screenshots: true, skip_upload_changelogs: notes.empty?
        }
        return options.merge(release_status: "completed") if rollout.nil? || rollout >= 1

        options.merge(release_status: "inProgress", rollout: rollout.to_s)
      end
    end
  end
end
