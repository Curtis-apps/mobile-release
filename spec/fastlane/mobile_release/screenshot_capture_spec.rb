# frozen_string_literal: true

require "json"
require "tmpdir"

RSpec.describe Fastlane::MobileRelease::ScreenshotCapture do
  let(:config) { Fastlane::MobileRelease::Config.load(File.expand_path("../../../examples/flutter/release.yml", __dir__)) }
  let(:result) { Fastlane::MobileRelease::Shell::Result }
  let(:simulators) do
    { "devices" => { "iOS-26" => [{ "name" => "iPhone 17 Pro Max", "udid" => "SIM-1" },
                                  { "name" => "iPhone 17", "udid" => "SIM-2" }] } }.to_json
  end
  let(:adapter) do
    instance_double(Fastlane::MobileRelease::Adapters::Flutter).tap do |a|
      allow(a).to receive(:debug_build) { |platform:, **|
        platform == "ios" ? "/build/Runner.app" : "/build/app-debug.apk"
      }
    end
  end

  # xcrun, adb and maestro as the tests need them: maestro leaves one image per flow in its output.
  def fake_shell(devices: "List of devices attached\nemulator-5554\tdevice\n", shots: %w[01_dashboard 02_sector])
    calls = []
    runner = lambda do |command|
      calls << command
      output = case command.first(4).join(" ")
               when "xcrun simctl list devices" then simulators
               when /\Aadb devices/ then devices
               else ""
               end
      if command.first == "maestro"
        out = command[command.index("--test-output-dir") + 1]
        shots.each do |name|
          dir = File.join(out, "2026-12-13_1200", name, "takeScreenshot")
          FileUtils.mkdir_p(dir)
          File.write(File.join(dir, "#{name}.png"), "png")
        end
      end
      result.new(status: 0, output: output)
    end
    [Fastlane::MobileRelease::Shell.new(runner: runner), calls]
  end

  it "captures every flow per locale on the 6.9-inch simulator, with a clean status bar" do
    Dir.mktmpdir do |out|
      shell, calls = fake_shell
      shots = described_class.new(config, adapter: adapter, shell: shell, root: "/app")
                             .capture(app_name: "example", platforms: ["ios"], out: out)

      expect(shots["ios"].keys).to eq(%w[en-US es-ES])
      expect(shots["ios"]["es-ES"].map { |f| File.basename(f) }).to eq(%w[01_dashboard.png 02_sector.png])
      expect(calls).to include(["xcrun", "simctl", "install", "SIM-1", "/build/Runner.app"])
      expect(calls.find { |c| c[2] == "status_bar" }).to include("9:41")
      expect(calls).to include(["xcrun", "simctl", "spawn", "SIM-1", "defaults", "write", "-g", "AppleLocale",
                                "-string", "es_ES"])
      maestro = calls.find { |c| c.first == "maestro" }
      expect(maestro).to include("--device", "SIM-1", "/app/maestro/store", "APP_ID=com.example.app", "LOCALE=en-US")
    end
  end

  it "installs on the first emulator and sets the app's language there" do
    Dir.mktmpdir do |out|
      shell, calls = fake_shell
      described_class.new(config, adapter: adapter, shell: shell, root: "/app")
                     .capture(app_name: "example", platforms: ["android"], out: out)

      expect(calls).to include(["adb", "-s", "emulator-5554", "install", "-r", "/build/app-debug.apk"])
      expect(calls).to include(["adb", "-s", "emulator-5554", "shell", "cmd", "locale", "set-app-locales",
                                "com.example.app", "--locales", "es-ES"])
    end
  end

  it "needs a running emulator" do
    shell, = fake_shell(devices: "List of devices attached\n")

    expect do
      described_class.new(config, adapter: adapter, shell: shell).capture(app_name: "example", platforms: ["android"],
                                                                          out: Dir.mktmpdir)
    end.to raise_error(Fastlane::MobileRelease::BuildError, /no running Android emulator/)
  end

  it "names a missing simulator" do
    data = YAML.safe_load_file(config.path)
    data["screenshots"]["ios_device"] = "iPhone 99"
    other = Fastlane::MobileRelease::Config.new(data)
    shell, = fake_shell

    expect do
      described_class.new(other, adapter: adapter, shell: shell).capture(app_name: "example", platforms: ["ios"],
                                                                         out: Dir.mktmpdir)
    end
      .to raise_error(Fastlane::MobileRelease::BuildError, /no available simulator named 'iPhone 99'/)
  end

  it "hands each locale to the entrypoint driver instead of Maestro when configured" do
    data = YAML.safe_load_file(config.path)
    data["screenshots"]["driver"] = "entrypoint"
    entrypoint = instance_double(Fastlane::MobileRelease::EntrypointDriver, capture: ["/out/01.png"])
    shell, calls = fake_shell

    capture = described_class.new(Fastlane::MobileRelease::Config.new(data), adapter: adapter, shell: shell,
                                                                             entrypoint: entrypoint)
    capture.capture(app_name: "example", platforms: ["ios"], out: "/out")

    expect(entrypoint).to have_received(:capture).with(platform: "ios", device: "SIM-1", app_id: "com.example.app",
                                                       folder: "/out/ios/en-US")
    expect(calls.map(&:first)).not_to include("maestro")
  end

  it "passes the variables named in flow_env to the flows, and needs them set" do
    data = YAML.safe_load_file(config.path)
    data["screenshots"]["flow_env"] = %w[LOGIN_EMAIL LOGIN_PASSWORD]
    with_env = Fastlane::MobileRelease::Config.new(data)
    shell, calls = fake_shell
    env = { "LOGIN_EMAIL" => "lucia@example.test", "LOGIN_PASSWORD" => "secret" }

    described_class.new(with_env, adapter: adapter, shell: shell, root: "/app", env: env)
                   .capture(app_name: "example", platforms: ["ios"], out: Dir.mktmpdir)

    expect(calls.find do |c|
      c.first == "maestro"
    end).to include("LOGIN_EMAIL=lucia@example.test", "LOGIN_PASSWORD=secret")
    expect do
      described_class.new(with_env, adapter: adapter, shell: fake_shell.first, env: {})
                     .capture(app_name: "example", platforms: ["ios"], out: Dir.mktmpdir)
    end.to raise_error(Fastlane::MobileRelease::BuildError, "screenshots.flow_env: LOGIN_EMAIL, LOGIN_PASSWORD not set")
  end

  it "fills {app} in the flows folder" do
    data = YAML.safe_load_file(config.path)
    data["screenshots"]["flows"] = "maestro/store/{app}"
    shell, calls = fake_shell
    described_class.new(Fastlane::MobileRelease::Config.new(data), adapter: adapter, shell: shell, root: "/app")
                   .capture(app_name: "example", platforms: ["ios"], out: Dir.mktmpdir)

    expect(calls.find { |c| c.first == "maestro" }).to include("/app/maestro/store/example")
  end

  it "says when the flows took no screenshot" do
    shell, = fake_shell(shots: [])

    expect do
      described_class.new(config, adapter: adapter, shell: shell).capture(app_name: "example", platforms: ["ios"],
                                                                          out: Dir.mktmpdir)
    end
      .to raise_error(Fastlane::MobileRelease::BuildError, /took no screenshot/)
  end
end
