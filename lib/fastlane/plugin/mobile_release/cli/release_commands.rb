# frozen_string_literal: true

module Fastlane
  module MobileRelease
    class CLI
      # The commands around a release rather than a build: notes, tags and the release pull request.
      module ReleaseCommands
        private

        # Explicit notes, else the changelog since the last tag, else just the build number (for
        # example outside a git checkout or without the GitHub CLI).
        def notes
          return File.read(@options[:notes_file]) if @options[:notes_file]
          return @options[:notes] if @options[:notes]

          @notes ||= begin
            changelog.tester_notes(build_number: build_number, revision: revision)
          rescue BuildError, Errno::ENOENT
            "Build #{build_number}"
          end
        end

        def changelog
          @changelog ||= Changelog.new(app: @options[:app], exclude_types: config.notes_exclude_types,
                                       source: GitHubSource.new(shell: @shell))
        end

        def revision
          branch = @shell.run(%w[git rev-parse --abbrev-ref HEAD]).output.strip
          sha = @shell.run(%w[git rev-parse --short HEAD]).output.strip
          "#{branch}@#{sha}"
        end

        # notes and tag take no environment, so they never ask the stores for a number.
        def given_build_number = @options[:build_number] || "local"

        def print_notes
          unless @options[:for] == "store"
            return @out.puts(changelog.tester_notes(build_number: given_build_number,
                                                    revision: revision))
          end

          drafts = store_drafts
          if @options[:write]
            StoreNotes.new(env: @env).write(drafts, listing_dir)
            return @out.puts("Wrote release_notes.txt for #{drafts.keys.join(', ')}")
          end
          drafts.each { |locale, text| @out.puts("#{locale}\n#{text}\n\n") }
        end

        def store_drafts = StoreNotes.new(env: @env).draft(changelog.user_visible, config.locales)

        def listing_dir = File.join(File.dirname(File.expand_path(config.path)), "store", @options[:app])

        def tag
          version = VersionFile.new(config).current
          name = "#{Changelog.tag_prefix(@options[:app])}#{version}"
          body = changelog.tester_notes(build_number: given_build_number, revision: revision)
          [["git", "tag", "-a", name, "-m", "#{@options[:app]} #{version} (#{given_build_number})"],
           ["git", "push", "origin", name],
           ["gh", "release", "create", name, "--title", "#{@options[:app]} #{version}", "--notes",
            body]].each do |command|
            result = @shell.run(command)
            raise BuildError, "#{command.first(2).join(' ')} failed:\n#{result.output}" unless result.success?
          end
          @out.puts("Tagged #{name}")
        end

        # The release pull request carries the store notes draft when the app keeps a listing.
        def draft_store_notes
          return unless File.directory?(listing_dir)

          StoreNotes.new(env: @env).write(store_drafts, listing_dir)
        rescue BuildError => e
          @out.puts("Store notes not drafted (#{e.message.lines.first.strip}); write them in the pull request")
        end

        # --screenshots also regenerates the store images and puts their before/after gallery in the
        # pull request.
        def prepare
          version = VersionFile.new(config).bump(@options[:bump])
          branch = "release/#{@options[:app]}-#{version}"
          draft_store_notes
          refresh_screenshots if @options[:screenshots]
          git!(["git", "switch", "-c", branch], ["git", "add", "-A", "."],
               ["git", "commit", "-am", "chore(release): #{@options[:app]} #{version}"],
               ["git", "push", "-u", "origin", branch])
          body = "Release #{version} of #{@options[:app]}. Merging it ships the release."
          body += "\n\n#{gallery('origin/main')}" if @options[:screenshots]
          git!(["gh", "pr", "create", "--title", "chore(release): #{@options[:app]} #{version}", "--body", body])
          @out.puts("Opened #{branch}")
        end

        def refresh_screenshots
          @runner.call("screenshots", step: "all", app: @options[:app], platform: "all", version: nil,
                                      config_path: @options[:config])
        end

        def git!(*commands)
          commands.each do |command|
            result = @shell.run(command)
            raise BuildError, "#{command.first(2).join(' ')} failed:\n#{result.output}" unless result.success?
          end
        end
      end
    end
  end
end
