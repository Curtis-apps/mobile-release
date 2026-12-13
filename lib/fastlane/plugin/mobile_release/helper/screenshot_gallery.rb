# frozen_string_literal: true

module Fastlane
  module MobileRelease
    # A before/after gallery of the store images a branch changes, as Markdown for the release pull
    # request: one row per added, changed or removed image, linking to both versions on GitHub.
    class ScreenshotGallery
      STATUS = { "A" => "added", "M" => "changed", "D" => "removed" }.freeze

      def initialize(shell: Shell.new)
        @shell = shell
      end

      def markdown(dir:, base:, head:, repo:)
        changes = changed(dir, base)
        return "No store screenshot changed." if changes.empty?

        rows = changes.map do |status, path|
          before = status == "A" ? "" : image(repo, base, path)
          after = status == "D" ? "" : image(repo, head, path)
          "| `#{path.delete_prefix("#{dir}/")}` | #{STATUS.fetch(status, status)} | #{before} | #{after} |"
        end
        "### Store screenshots\n\n| Image | | Before | After |\n|---|---|---|---|\n#{rows.join("\n")}"
      end

      private

      def changed(dir, base)
        result = @shell.run(["git", "diff", "--name-status", "--no-renames", base, "--", dir])
        raise BuildError, "git diff failed:\n#{result.output}" unless result.success?

        result.output.lines.map(&:split).select { |status, path| path&.end_with?(".png") && STATUS.key?(status) }
      end

      def image(repo, ref, path) = "<img src=\"https://github.com/#{repo}/blob/#{ref}/#{path}?raw=true\" width=\"180\">"
    end
  end
end
