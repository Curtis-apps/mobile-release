# frozen_string_literal: true

require "json"
require "fileutils"
require "tmpdir"

module Fastlane
  module MobileRelease
    # Captures the raw store screenshots of one app: builds it in the screenshots environment
    # (fixed demo data), installs it on an iOS simulator and an Android emulator, and runs the
    # app's Maestro flows once per locale.
    #
    # With screenshots.driver: entrypoint (Flutter), EntrypointDriver replaces Maestro.
    #
    # Flows take relative names (`takeScreenshot: 01_home`): Maestro only writes inside its own
    # output folder. Raw images land in <out>/<platform>/<locale>/<name>.png.
    class ScreenshotCapture
      def initialize(config, adapter:, shell: Shell.new, root: Dir.pwd, entrypoint: nil, hooks: nil, env: ENV)
        @env = env
        @entrypoint = entrypoint || EntrypointDriver.new(shell: shell)
        @hooks = hooks || Hooks.new(config)
        @config = config
        @adapter = adapter
        @shell = shell
        @root = root
        @settings = config.screenshots || raise(BuildError, "#{config.path}: no screenshots section")
      end

      # { "ios" => { "en-US" => [paths] }, ... }
      def capture(app_name:, platforms:, out:)
        app = @config.app_in(app_name, @settings.environment)
        environment = @config.environment_for(@settings.environment, app_name)
        platforms.to_h do |platform|
          @hooks.before_build(app: app, environment: environment, platform: platform)
          build = @adapter.debug_build(platform: platform, app: app, environment: environment)
          device = platform == "ios" ? prepare_simulator(build, app.ios.bundle_id) : prepare_emulator(build)
          shots = @config.locales.to_h do |locale|
            [locale, capture_locale(platform, device, app, locale, File.join(out, platform, locale))]
          end
          [platform, shots]
        end
      end

      private

      def capture_locale(platform, device, app, locale, folder)
        app_id = platform == "ios" ? app.ios.bundle_id : app.android.package
        platform == "ios" ? ios_locale(device, locale) : android_locale(device, app_id, locale)
        if @settings.driver == "entrypoint"
          return @entrypoint.capture(platform: platform, device: device, app_id: app_id, folder: folder)
        end

        Dir.mktmpdir("maestro") do |output|
          flows = File.join(@root, @settings.flows.gsub("{app}", app.name))
          run!(["maestro", "--device", device, "test", flows, "--test-output-dir", output,
                "-e", "APP_ID=#{app_id}", "-e", "LOCALE=#{locale}", *flow_variables])
          collect(output, folder)
        end
      end

      # screenshots.flow_env, from the environment; a variable that is not set stops the capture.
      def flow_variables
        missing = @settings.flow_env.reject { |name| @env[name] }
        raise BuildError, "screenshots.flow_env: #{missing.join(', ')} not set" if missing.any?

        @settings.flow_env.flat_map { |name| ["-e", "#{name}=#{@env[name]}"] }
      end

      def collect(output, folder)
        FileUtils.rm_rf(folder)
        FileUtils.mkdir_p(folder)
        shots = Dir[File.join(output, "**", "takeScreenshot", "*.png")].map do |file|
          FileUtils.cp(file, File.join(folder, File.basename(file))).then { File.join(folder, File.basename(file)) }
        end
        if shots.empty?
          raise BuildError,
                "the flows in #{@settings.flows} took no screenshot (use takeScreenshot: NN_name)"
        end

        shots.sort
      end

      def prepare_simulator(app_path, bundle_id)
        udid = simulator(@settings.ios_device)
        @shell.run(["xcrun", "simctl", "boot", udid]) # fails harmlessly when already booted
        run!(["xcrun", "simctl", "bootstatus", udid, "-b"])
        run!(["xcrun", "simctl", "status_bar", udid, "override", "--time", "9:41", "--batteryState", "charged",
              "--batteryLevel", "100", "--cellularBars", "4", "--wifiBars", "3"])
        @shell.run(["xcrun", "simctl", "uninstall", udid, bundle_id])
        run!(["xcrun", "simctl", "install", udid, app_path])
        udid
      end

      def simulator(name)
        devices = JSON.parse(run!(%w[xcrun simctl list devices available -j]).output).fetch("devices").values.flatten
        found = devices.find { |d| d["name"] == name }
        raise BuildError, "no available simulator named '#{name}' (screenshots.ios_device)" unless found

        found["udid"]
      end

      def ios_locale(udid, locale)
        language, region = locale.split("-")
        run!(["xcrun", "simctl", "spawn", udid, "defaults", "write", "-g", "AppleLanguages", "-array", locale,
              language])
        run!(["xcrun", "simctl", "spawn", udid, "defaults", "write", "-g", "AppleLocale", "-string",
              [language, region].compact.join("_")])
      end

      def prepare_emulator(apk)
        serial = @settings.android_device || first_emulator
        adb(serial, "install", "-r", apk)
        adb(serial, "shell", "settings", "put", "global", "sysui_demo_allowed", "1")
        adb(serial, "shell", "am", "broadcast", "-a", "com.android.systemui.demo", "-e", "command", "clock", "-e",
            "hhmm", "0941")
        serial
      end

      def first_emulator
        serial = run!(%w[adb devices]).output.lines.map(&:split).find do |cols|
          cols[0]&.start_with?("emulator-") && cols[1] == "device"
        end
        raise BuildError, "no running Android emulator (start one, or set screenshots.android_device)" unless serial

        serial[0]
      end

      # Per-app language (Android 13+), so the device keeps its own.
      def android_locale(serial, package, locale)
        adb(serial, "shell", "cmd", "locale", "set-app-locales", package, "--locales", locale)
      end

      def adb(serial, *args) = run!(["adb", "-s", serial, *args])

      def run!(command)
        result = @shell.run(command)
        unless result.success?
          raise BuildError,
                "#{command.first(3).join(' ')} failed:\n#{result.output.lines.last(30).join}"
        end

        result
      end
    end
  end
end
