# frozen_string_literal: true

require "fileutils"

# A Shell whose runner records each command and, like the real tools, leaves the artifact the
# command would produce, so adapters can be tested without Xcode, Gradle or Flutter.
module FakeBuildShell
  Result = Fastlane::MobileRelease::Shell::Result

  def fake_shell(root, artifacts: {}, fail_with: nil)
    calls = []
    runner = lambda do |command|
      calls << command
      next Result.new(status: 65, output: fail_with) if fail_with && command.first == "xcodebuild"

      if command[0..1] == %w[xcodebuild archive]
        FileUtils.mkdir_p(command[command.index("-archivePath") + 1])
      else
        artifacts.each do |matcher, file|
          next unless command.join(" ").include?(matcher)

          FileUtils.mkdir_p(File.dirname(File.join(root, file)))
          FileUtils.touch(File.join(root, file))
        end
      end
      Result.new(status: 0, output: "ok")
    end
    [Fastlane::MobileRelease::Shell.new(runner: runner, sleeper: ->(_) {}), calls]
  end
end

RSpec.configure { |c| c.include FakeBuildShell }
