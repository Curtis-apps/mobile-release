# frozen_string_literal: true

require "fileutils"

module Fastlane
  module MobileRelease
    # Flutter-only capture without driving the UI. The app is built from a screenshots entry point
    # (environments.<screenshots>.target) that walks through the screens on its own:
    #
    #   1. it shows a screen and writes <name>.ready into mobile-release/ in its own storage
    #      (Documents on iOS, getExternalFilesDir on Android);
    #   2. the driver takes the screenshot and answers with <name>.done in the same folder;
    #   3. the app moves on, and writes `finished` after the last screen.
    #
    # See examples/flutter/lib/main_screenshots.dart for the app side.
    class EntrypointDriver
      MARKERS = "mobile-release"

      def initialize(shell:, sleeper: ->(seconds) { sleep(seconds) }, timeout: 120, poll: 0.5)
        @shell = shell
        @sleeper = sleeper
        @timeout = timeout
        @poll = poll
      end

      def capture(platform:, device:, app_id:, folder:)
        FileUtils.rm_rf(folder)
        FileUtils.mkdir_p(folder)
        storage = if platform == "ios"
                    IosStorage.new(@shell, device,
                                   app_id)
                  else
                    AndroidStorage.new(@shell, device, app_id)
                  end
        storage.reset
        storage.launch
        shots = walk(storage, folder)
        raise BuildError, "the screenshots entry point marked no screen ready" if shots.empty?

        shots
      end

      private

      def walk(storage, folder)
        shots = []
        waited = 0.0
        loop do
          files = storage.list
          return shots if files.include?("finished")

          pending = files.grep(/\.ready\z/).map { |f| f.delete_suffix(".ready") } - shots.map do |s|
            File.basename(s, ".png")
          end
          if pending.empty?
            raise BuildError, timeout_message(shots) if waited >= @timeout

            @sleeper.call(@poll)
            waited += @poll
            next
          end
          pending.sort.each { |name| shots << shoot(storage, folder, name) }
          waited = 0.0
        end
      end

      def shoot(storage, folder, name)
        file = File.join(folder, "#{name}.png")
        storage.screenshot(file)
        storage.touch("#{name}.done")
        file
      end

      def timeout_message(shots)
        after = shots.empty? ? "the first screen" : File.basename(shots.last, ".png")
        "no screen became ready within #{@timeout}s after #{after} (and no `finished` marker)"
      end

      # The app's data container on the simulator is a folder of the host.
      class IosStorage
        def initialize(shell, udid, bundle_id)
          @shell = shell
          @udid = udid
          @bundle_id = bundle_id
        end

        def reset = FileUtils.rm_rf(dir)
        def list = Dir.exist?(dir) ? Dir.children(dir) : []
        def touch(name) = FileUtils.touch(File.join(dir, name))

        def launch
          run!(["xcrun", "simctl", "terminate", @udid, @bundle_id], ignore: true)
          run!(["xcrun", "simctl", "launch", @udid, @bundle_id])
        end

        def screenshot(file) = run!(["xcrun", "simctl", "io", @udid, "screenshot", file])

        private

        def dir
          @dir ||= File.join(run!(["xcrun", "simctl", "get_app_container", @udid, @bundle_id, "data"]).output.strip,
                             "Documents", MARKERS)
        end

        def run!(command, ignore: false)
          result = @shell.run(command)
          raise BuildError, "#{command.first(3).join(' ')} failed:\n#{result.output}" unless result.success? || ignore

          result
        end
      end

      # The app's external files folder, reachable with adb and no permission.
      class AndroidStorage
        def initialize(shell, serial, package)
          @shell = shell
          @serial = serial
          @package = package
          @dir = "/sdcard/Android/data/#{package}/files/#{MARKERS}"
        end

        def reset = adb("shell", "rm", "-rf", @dir)
        def list = adb("shell", "ls", @dir, ignore: true).then { |r| r.success? ? r.output.split : [] }
        def touch(name) = adb("shell", "touch", "#{@dir}/#{name}")

        def launch
          adb("shell", "am", "force-stop", @package)
          adb("shell", "monkey", "-p", @package, "-c", "android.intent.category.LAUNCHER", "1")
        end

        def screenshot(file)
          adb("shell", "screencap", "-p", "/sdcard/mobile-release-shot.png")
          adb("pull", "/sdcard/mobile-release-shot.png", file)
        end

        private

        def adb(*args, ignore: false)
          result = @shell.run(["adb", "-s", @serial, *args])
          raise BuildError, "adb #{args.first(2).join(' ')} failed:\n#{result.output}" unless result.success? || ignore

          result
        end
      end
    end
  end
end
