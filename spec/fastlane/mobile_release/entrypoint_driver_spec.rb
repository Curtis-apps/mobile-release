# frozen_string_literal: true

require "tmpdir"

RSpec.describe Fastlane::MobileRelease::EntrypointDriver do
  let(:result) { Fastlane::MobileRelease::Shell::Result }

  # A simulator whose app container is a host folder; the "app" marks screens ready as the driver
  # answers the previous one.
  def ios_run(screens:, finish: true)
    Dir.mktmpdir do |container|
      markers = File.join(container, "Documents", "mobile-release")
      calls = []
      runner = lambda do |command|
        calls << command
        case command[2]
        when "get_app_container" then next result.new(status: 0, output: "#{container}\n")
        when "launch"
          FileUtils.mkdir_p(markers)
          FileUtils.touch(File.join(markers, "#{screens.first}.ready")) if screens.any?
        when "io" then File.write(command.last, "png")
        end
        result.new(status: 0, output: "")
      end
      sleeper = lambda do |_|
        done = screens.count { |s| File.exist?(File.join(markers, "#{s}.done")) }
        next FileUtils.touch(File.join(markers, "#{screens[done]}.ready")) if done < screens.size

        FileUtils.touch(File.join(markers, "finished")) if finish
      end
      driver = described_class.new(shell: Fastlane::MobileRelease::Shell.new(runner: runner), sleeper: sleeper,
                                   timeout: 2, poll: 1)
      yield driver.capture(platform: "ios", device: "SIM-1", app_id: "com.example.app",
                           folder: File.join(container, "out")), calls, markers
    end
  end

  it "takes one screenshot per ready screen, answers each, and stops at finished" do
    ios_run(screens: %w[01_dashboard 02_sector]) do |shots, calls, markers|
      expect(shots.map { |f| File.basename(f) }).to eq(%w[01_dashboard.png 02_sector.png])
      expect(Dir.children(markers)).to include("01_dashboard.done", "02_sector.done")
      expect(calls).to include(["xcrun", "simctl", "launch", "SIM-1", "com.example.app"])
      expect(calls.select { |c| c[2] == "io" }.size).to eq(2)
    end
  end

  it "names the last screen when the next one never comes" do
    expect { ios_run(screens: %w[01_dashboard], finish: false) { nil } }
      .to raise_error(Fastlane::MobileRelease::BuildError, /no screen became ready within 2s after 01_dashboard/)
  end

  it "reads and answers the markers on Android with adb" do
    listings = ["01_dashboard.ready", "01_dashboard.ready 01_dashboard.done finished"]
    calls = []
    runner = lambda do |command|
      calls << command
      output = command[3..4] == %w[shell ls] ? listings.shift.to_s : ""
      File.write(command.last, "png") if command[3] == "pull"
      result.new(status: 0, output: output)
    end
    Dir.mktmpdir do |out|
      shots = described_class.new(shell: Fastlane::MobileRelease::Shell.new(runner: runner), sleeper: ->(_) {})
                             .capture(platform: "android", device: "emulator-5554", app_id: "com.example.app",
                                      folder: out)

      expect(shots).to eq(["#{out}/01_dashboard.png"])
      expect(calls).to include(["adb", "-s", "emulator-5554", "shell", "touch",
                                "/sdcard/Android/data/com.example.app/files/mobile-release/01_dashboard.done"])
    end
  end
end
