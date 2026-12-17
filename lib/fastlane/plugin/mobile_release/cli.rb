# frozen_string_literal: true

require "optparse"
require "fastlane"
require "fastlane/plugin/mobile_release"
require_relative "cli/release_commands"

# Without a Fastfile nothing loads fastlane's built-in actions (upload_to_play_store,
# upload_to_testflight, deliver...), which the plugin calls by constant.
Fastlane.load_actions

module Fastlane
  module MobileRelease
    # `mobile-release`: the same entry point on a laptop and in CI. Every command calls the
    # plugin's actions directly, so no Fastfile is needed.
    class CLI
      include ReleaseCommands

      USAGE = <<~TEXT
        Usage: mobile-release <command> [options]

        Commands:
          check                         validate release.yml
          build-number --app A --env E  print the next build number
          build  --platform P --app A --env E [--format aab|apk] [--build-number N]
          ship   --platform P --app A --env E [--build-number N] [--notes TEXT | --notes-file F]
                 build, then upload to the environment's destination (TestFlight, Play, Firebase)
          promote --platform android --app A [--from TRACK] [--rollout F]
          promote --platform ios --app A --version X.Y.Z --build-number N
          listing check --app A         check store/<app>/ against both stores' limits
          listing sync --app A --platform P [--version X.Y.Z]
                 upload store/<app>/ where its texts differ from the store's
          screenshots capture|compose|all|upload --app A [--platform P] [--version X.Y.Z]
                 capture: raw images from the app's Maestro flows, per locale;
                 compose: store images with captions from store/<app>/<locale>/screenshots.yml;
                 upload: only the images the store does not have yet
          screenshots gallery --app A [--base REF]
                 before/after Markdown of the store images this branch changes
          notes --app A [--build-number N]
                 tester notes: pull requests merged since the app's last tag, grouped by story
          notes --app A --for store [--write]
                 store "What's New" per locale (Claude with ANTHROPIC_API_KEY, else a plain list);
                 --write puts it in store/<app>/<locale>/release_notes.txt
          signing install|cleanup
                 manual iOS signing on a shared Mac: a per-job keychain with the distribution
                 certificate and the provisioning profile from IOS_* env (see scripts/ios_signing.sh);
                 afterwards ship signs with them instead of the App Store Connect API key
          tag --app A [--build-number N]
                 tag <app>-v<version> and publish a GitHub Release with the notes
          prepare --app A --bump patch|minor|major [--screenshots]
                 bump the version on a release/<app>-<version> branch and open a pull request

        P is ios or android (ship also takes all). Options common to every command:
          --config PATH   release.yml (default ./release.yml)
      TEXT

      # Runs a fastlane action by name with plain options and the CLI's environment.
      class ActionRunner
        def initialize(env) = @env = env

        def call(name, **options)
          klass = Fastlane::Actions.const_get("MobileRelease#{name.split('_').map(&:capitalize).join}Action")
          params = FastlaneCore::Configuration.create(klass.available_options, options.compact)
          klass.method(:run).parameters.any? { |_, n| n == :env } ? klass.run(params, env: @env) : klass.run(params)
        end
      end

      def self.start(argv, out: $stdout, env: ENV, runner: nil, shell: Shell.new)
        new(argv.dup, out: out, env: env, runner: runner, shell: shell).run
      end

      def initialize(argv, out:, env:, runner:, shell:)
        @command = argv.shift
        @argv = argv
        @out = out
        @shell = shell
        @env = Secrets.with_keychain(env, shell: shell)
        @runner = runner || ActionRunner.new(@env)
        @options = { config: @env["MOBILE_RELEASE_CONFIG"] || "release.yml" }
      end

      # command => [options it takes, options it requires, method]
      COMMANDS = {
        "check" => [[], [], :check],
        "build-number" => [%i[app env], %i[app env], :print_build_number],
        "build" => [%i[platform app env format build_number], %i[platform app env], :build_platform],
        "ship" => [%i[platform app env build_number notes notes_file], %i[platform app env], :ship],
        "promote" => [%i[platform app from rollout version build_number], %i[platform app], :promote],
        "prepare" => [%i[app bump screenshots], %i[app bump], :prepare],
        "listing" => [%i[app platform version], %i[app], :listing],
        "screenshots" => [%i[app platform version base], %i[app], :screenshots],
        "notes" => [%i[app build_number for write], %i[app], :print_notes],
        "tag" => [%i[app build_number], %i[app], :tag],
        "signing" => [[], [], :signing]
      }.freeze

      FLAGS = %i[write screenshots].freeze

      def run
        return @out.puts(USAGE) || 0 if [nil, "-h", "--help", "help"].include?(@command)

        takes, requires, method_name = COMMANDS.fetch(@command) do
          raise OptionParser::InvalidArgument, "unknown command '#{@command}'"
        end
        parse_options(takes, requires)
        send(method_name)
        0
      end

      private

      def parse_options(takes, requires)
        parser = OptionParser.new
        parser.on("--config PATH") { |v| @options[:config] = v }
        takes.each do |n|
          next parser.on("--#{flag(n)}") { @options[n] = true } if FLAGS.include?(n)

          parser.on("--#{flag(n)} VALUE") { |v| @options[n] = v }
        end
        parser.parse!(@argv)
        missing = requires - @options.keys
        raise OptionParser::MissingArgument, missing.map { |n| "--#{flag(n)}" }.join(", ") if missing.any?
      end

      def flag(name) = name.to_s.tr("_", "-")

      def signing
        action = @argv.shift
        unless %w[install cleanup].include?(action)
          raise OptionParser::InvalidArgument, "signing takes install or cleanup"
        end

        result = @shell.run(["bash", File.expand_path("scripts/ios_signing.sh", __dir__), action])
        @out.puts(result.output)
        raise BuildError, "signing #{action} failed" unless result.success?
      end

      def print_build_number = @out.puts(build_number)

      def build_platform = build(@options[:platform])

      def config = @config ||= Config.load(@options[:config])

      def check
        @out.puts("#{config.path}: #{config.framework}, apps #{config.apps.keys.join(', ')}, " \
                  "environments #{config.environments.keys.join(', ')}")
      end

      def build_number
        @build_number ||= (@options[:build_number] || @runner.call("build_number", app: @options[:app],
                                                                                   environment: @options[:env],
                                                                                   config_path: @options[:config])).to_i
      end

      def build(platform, format: @options[:format] || "aab")
        @runner.call("build", platform: platform, app: @options[:app], environment: @options[:env], format: format,
                              build_number: build_number, config_path: @options[:config])
      end

      def ship
        platforms = @options[:platform] == "all" ? %w[ios android] : [@options[:platform]]
        environment = config.environment(@options[:env])
        build_number # once, for every platform
        platforms.each { |p| ship_platform(p, environment.public_send(p)) }
      end

      def ship_platform(platform, destination)
        if destination == "none"
          return @out.puts("#{platform}: environment '#{@options[:env]}' has no #{platform} destination")
        end

        platform == "ios" ? ship_ios(destination) : ship_android(destination)
      end

      def ship_ios(destination)
        archive = build("ios")
        ipa = @runner.call("export_ios", app: @options[:app], archive_path: archive, destination: destination,
                                         config_path: @options[:config])
        if destination == "testflight"
          @runner.call("testflight", app: @options[:app], environment: @options[:env], ipa: ipa, changelog: notes,
                                     config_path: @options[:config])
        else
          firebase(ipa, "ios")
        end
      end

      def ship_android(destination)
        if destination == "play"
          aab = build("android", format: "aab")
          @runner.call("play", app: @options[:app], environment: @options[:env], aab: aab, release_notes: play_notes,
                               config_path: @options[:config])
        else
          firebase(build("android", format: "apk"), "android")
        end
      end

      def firebase(file, platform)
        # The environment variable wins over firebase.app_ids in release.yml.
        app_id = @env["FIREBASE_APP_ID_#{platform.upcase}"] || @env["FIREBASE_APP_ID"]
        @runner.call("firebase", environment: @options[:env], app: @options[:app], file: file, app_id: app_id,
                                 notes: notes, config_path: @options[:config])
      end

      def play_notes = config.locales.to_h { |locale| [locale, notes] }

      def promote
        @runner.call("promote", platform: @options[:platform], app: @options[:app], from: @options[:from],
                                rollout: @options[:rollout]&.to_f, version: @options[:version],
                                build_number: @options[:build_number], config_path: @options[:config])
      end

      def listing
        subcommand = @argv.shift
        return listing_sync if subcommand == "sync"
        unless subcommand == "check"
          raise OptionParser::InvalidArgument,
                "listing takes check or sync (got '#{subcommand}')"
        end

        found = listing_for(@options[:app]).problems
        raise ListingError, found.join("\n") if found.any?

        @out.puts("store/#{@options[:app]}: OK for the App Store and Google Play")
      end

      def screenshots
        step = @argv.shift
        return @out.puts(gallery(@options[:base] || "origin/main")) if step == "gallery"
        unless %w[capture compose all upload].include?(step)
          raise OptionParser::InvalidArgument,
                "screenshots takes capture, compose, all, upload or gallery (got '#{step}')"
        end

        @runner.call("screenshots", step: step, app: @options[:app], platform: @options[:platform] || "all",
                                    version: @options[:version], config_path: @options[:config])
      end

      def gallery(base)
        repo = @shell.run(%w[gh repo view --json nameWithOwner --jq .nameWithOwner]).output.strip
        head = @shell.run(%w[git rev-parse HEAD]).output.strip
        dir = File.join(File.dirname(@options[:config]), "store", @options[:app], "screenshots").delete_prefix("./")
        ScreenshotGallery.new(shell: @shell).markdown(dir: dir, base: base, head: head, repo: repo)
      end

      def listing_sync
        raise OptionParser::MissingArgument, "--platform" unless @options[:platform]

        platforms = @options[:platform] == "all" ? %w[ios android] : [@options[:platform]]
        platforms.each do |platform|
          @runner.call("listing", platform: platform, app: @options[:app], version: @options[:version],
                                  config_path: @options[:config])
        end
      end

      def listing_for(app) = Listing.load(File.dirname(File.expand_path(config.path)), app)
    end
  end
end
