# frozen_string_literal: true

require "yaml"

module Fastlane
  module MobileRelease
    # Raised for any problem in release.yml; the message names the file and the field.
    class ConfigError < StandardError; end

    # The app's release.yml, validated and turned into plain value objects.
    #
    #   config = Fastlane::MobileRelease::Config.load("release.yml")
    #   config.apps.fetch("example").ios.bundle_id
    #   config.environment("production").ios   # => "testflight"
    class Config
      FRAMEWORKS = %w[flutter cmp].freeze
      IOS_DESTINATIONS = %w[testflight firebase none].freeze
      ANDROID_DESTINATIONS = %w[play firebase none].freeze
      PLAY_TRACKS = %w[internal alpha beta production].freeze
      SCREENSHOT_DRIVERS = %w[maestro entrypoint].freeze
      DEFAULTS = {
        "flutter" => { module: "app", ios_project: "ios" },
        "cmp" => { module: "androidApp", ios_project: "iosApp" }
      }.freeze

      # scheme and configuration are nil unless set: each build adapter knows its defaults
      # (they depend on the flavor).
      IosApp = Data.define(:bundle_id, :team_id, :scheme, :configuration, :project)
      AndroidApp = Data.define(:package, :module_name)
      # accent: this app's screenshot colour when several brands share one release.yml.
      App = Data.define(:name, :flavor, :ios, :android, :accent) do
        # The flavor for one environment: "{env}" and "{Env}" in it become the environment's
        # name, as is or capitalised ("brand{Env}" in production is "brandProduction").
        def flavor_for(environment)
          return nil if flavor.nil?

          flavor.gsub("{env}", environment).gsub("{Env}", environment[0].upcase + environment[1..])
        end
      end
      # target: the Flutter entry point (-t), nil for the default lib/main.dart.
      # id_suffix: appended to every bundle id and package in this environment (".uat").
      # firebase_app_ids: { app => { "ios" => id, "android" => id } }.
      Environment = Data.define(:name, :config, :target, :ios, :android, :firebase_groups, :id_suffix,
                                :firebase_app_ids)
      # ios_device: simulator name (default iPhone 17 Pro Max, the 6.9" size Apple requires);
      # android_device: adb serial (default: the first running emulator); accent: caption colour.
      # flow_env: names of environment variables passed on to the Maestro flows (accounts, codes);
      # only the names live in release.yml, the values come from the environment.
      Screenshots = Data.define(:environment, :flows, :driver, :ios_device, :android_device, :accent, :flow_env)

      attr_reader :path, :framework, :version, :apps, :environments, :testflight_groups,
                  :play_track, :play_rollout, :locales, :notes_exclude_types, :screenshots, :before_build

      def self.load(path)
        raise ConfigError, "#{path}: file not found" unless File.exist?(path)

        data = YAML.safe_load_file(path, permitted_classes: [], aliases: false)
        new(data, path: path)
      rescue Psych::SyntaxError => e
        raise ConfigError, "#{path}: invalid YAML (#{e.problem} at line #{e.line})"
      end

      def initialize(data, path: "release.yml")
        @path = path
        root = Node.new(data, path, nil)
        root.only(%w[framework version apps environments testflight play locales notes screenshots hooks])
        @framework = root.enum("framework", FRAMEWORKS)
        @version = parse_version(root)
        @apps = parse_apps(root.map("apps"))
        @environments = parse_environments(root.map("environments"))
        parse_stores(root)
        @locales = root.optional_list("locales") || ["en-US"]
        @notes_exclude_types = root.child("notes").tap { |n| n.only(%w[exclude_types]) }
                                   .optional_list("exclude_types") || %w[chore ci test build docs]
        @screenshots = parse_screenshots(root.child("screenshots"))
        @before_build = root.child("hooks").tap { |n| n.only(%w[before_build]) }.optional_string("before_build")
        freeze
      end

      def app(name)
        apps.fetch(name) { raise ConfigError, "#{path}: no app '#{name}' (apps: #{apps.keys.join(', ')})" }
      end

      # The app as it is built and shipped in one environment: its ids carry the environment's
      # id_suffix.
      def app_in(name, environment_name)
        app = app(name)
        suffix = environment(environment_name).id_suffix
        return app if suffix.nil?

        app.with(ios: app.ios&.with(bundle_id: app.ios.bundle_id + suffix),
                 android: app.android&.with(package: app.android.package + suffix))
      end

      # The environment for one app: {app}, {env} and {Env} in config and target filled in.
      def environment_for(environment_name, app_name)
        env = environment(environment_name)
        fill = lambda do |value|
          next nil if value.nil?

          value.gsub("{app}", app_name).gsub("{env}", env.name).gsub("{Env}", env.name[0].upcase + env.name[1..])
        end
        env.with(config: fill.call(env.config), target: fill.call(env.target))
      end

      def environment(name)
        environments.fetch(name) do
          raise ConfigError, "#{path}: no environment '#{name}' (environments: #{environments.keys.join(', ')})"
        end
      end

      private

      def parse_version(root)
        version = root.optional_string("version")
        if framework == "cmp" && version.nil?
          root.fail!("version", "is required for Compose Multiplatform (Flutter reads pubspec.yaml)")
        end
        root.fail!("version", "must look like 1.2.3, got '#{version}'") if version && version !~ /\A\d+\.\d+\.\d+\z/
        version
      end

      def parse_apps(apps)
        apps.fail!(nil, "needs at least one app") if apps.keys.empty?
        apps.keys.to_h do |name|
          app = apps.child(name)
          app.only(%w[flavor ios android accent])
          app.fail!(nil, "needs ios, android or both") unless app.key?("ios") || app.key?("android")
          [name, App.new(name: name, flavor: app.optional_string("flavor"),
                         ios: parse_ios(app), android: parse_android(app), accent: parse_color(app, "accent"))]
        end
      end

      def parse_ios(app)
        return nil unless app.key?("ios")

        ios = app.child("ios")
        ios.only(%w[bundle_id team_id scheme configuration project])
        IosApp.new(bundle_id: ios.string("bundle_id"), team_id: ios.string("team_id"),
                   scheme: ios.optional_string("scheme"), configuration: ios.optional_string("configuration"),
                   project: ios.optional_string("project") || DEFAULTS.fetch(framework)[:ios_project])
      end

      def parse_android(app)
        return nil unless app.key?("android")

        android = app.child("android")
        android.only(%w[package module])
        AndroidApp.new(package: android.string("package"),
                       module_name: android.optional_string("module") || DEFAULTS.fetch(framework)[:module])
      end

      def parse_environments(envs)
        envs.fail!(nil, "needs at least one environment") if envs.keys.empty?
        envs.keys.to_h do |name|
          env = envs.child(name)
          env.only(%w[config target ios android firebase id_suffix])
          firebase = env.child("firebase")
          firebase.only(%w[groups app_ids])
          environment = Environment.new(
            name: name, config: env.optional_string("config"), target: parse_target(env),
            ios: env.optional_enum("ios", IOS_DESTINATIONS) || "none",
            android: env.optional_enum("android", ANDROID_DESTINATIONS) || "none",
            firebase_groups: firebase.optional_list("groups") || [],
            id_suffix: parse_id_suffix(env), firebase_app_ids: parse_firebase_ids(firebase.child("app_ids"))
          )
          check_destinations(env, environment)
          [name, environment]
        end
      end

      def parse_id_suffix(env)
        suffix = env.optional_string("id_suffix")
        env.fail!("id_suffix", "must start with a dot, like .uat") if suffix && !suffix.match?(/\A\.[a-z][a-z0-9_]*\z/)
        suffix
      end

      def parse_firebase_ids(node)
        node.keys.to_h do |app_name|
          node.fail!(app_name, "names no app in apps") unless apps.key?(app_name)
          ids = node.child(app_name)
          ids.only(%w[ios android])
          [app_name, { "ios" => ids.optional_string("ios"), "android" => ids.optional_string("android") }.compact]
        end
      end

      def parse_target(env)
        target = env.optional_string("target")
        if target && framework != "flutter"
          env.fail!("target",
                    "is a Flutter entry point; Compose Multiplatform has none")
        end
        target
      end

      def check_destinations(env, environment)
        if environment.ios != "none" && apps.values.none?(&:ios)
          env.fail!("ios", "is #{environment.ios} but no app has an ios section")
        end
        return unless environment.android != "none" && apps.values.none?(&:android)

        env.fail!("android", "is #{environment.android} but no app has an android section")
      end

      def parse_stores(root)
        testflight = root.child("testflight")
        testflight.only(%w[groups])
        @testflight_groups = testflight.optional_list("groups") || []
        play = root.child("play")
        play.only(%w[track rollout])
        @play_track = play.optional_enum("track", PLAY_TRACKS) || "internal"
        @play_rollout = play.optional_fraction("rollout")
      end

      def parse_screenshots(node)
        node.only(%w[environment flows driver ios_device android_device accent flow_env])
        return nil if node.empty?

        environment = node.string("environment")
        node.fail!("environment", "names no environment in environments") unless environments.key?(environment)
        Screenshots.new(environment: environment, flows: node.optional_string("flows") || "maestro/store",
                        driver: screenshot_driver(node),
                        ios_device: node.optional_string("ios_device") || "iPhone 17 Pro Max",
                        android_device: node.optional_string("android_device"), accent: screenshot_accent(node),
                        flow_env: node.optional_list("flow_env") || [])
      end

      def screenshot_driver(node)
        driver = node.optional_enum("driver", SCREENSHOT_DRIVERS) || "maestro"
        if driver == "entrypoint" && framework != "flutter"
          node.fail!("driver",
                     "entrypoint works only with Flutter; use maestro")
        end
        driver
      end

      def screenshot_accent(node) = parse_color(node, "accent") || "#0064F7"

      def parse_color(node, key)
        color = node.optional_string(key)
        node.fail!(key, "must be a colour like #0064F7") if color && !color.match?(/\A#\h{6}\z/)
        color
      end

      # One mapping in the YAML tree, with the dotted path used in error messages.
      class Node
        def initialize(value, file, path)
          @file = file
          @path = path
          @value = value.nil? ? {} : value
          fail!(nil, "must be a mapping") unless @value.is_a?(Hash)
          @value.each_key { |k| fail!(nil, "has a non-string key #{k.inspect}") unless k.is_a?(String) }
        end

        def keys = @value.keys
        def key?(key) = @value.key?(key)
        def empty? = @value.empty?

        def only(allowed)
          unknown = keys - allowed
          return if unknown.empty?

          fail!(unknown.first, "is not a known field (allowed: #{allowed.join(', ')})")
        end

        def child(key) = Node.new(@value[key], @file, join(key))

        def map(key)
          fail!(key, "is required") unless key?(key)
          child(key)
        end

        def string(key)
          fail!(key, "is required") unless key?(key)
          optional_string(key)
        end

        def optional_string(key)
          value = @value[key]
          return nil if value.nil?

          value = value.to_s if value.is_a?(Integer) || value.is_a?(Float)
          fail!(key, "must be a string") unless value.is_a?(String)
          fail!(key, "must not be empty") if value.strip.empty?
          value
        end

        def enum(key, allowed)
          fail!(key, "is required (one of: #{allowed.join(', ')})") unless key?(key)
          optional_enum(key, allowed)
        end

        def optional_enum(key, allowed)
          value = optional_string(key)
          return nil if value.nil?

          fail!(key, "must be one of: #{allowed.join(', ')} (got '#{value}')") unless allowed.include?(value)
          value
        end

        def optional_list(key)
          value = @value[key]
          return nil if value.nil?

          unless value.is_a?(Array) && value.all? { |v| v.is_a?(String) && !v.strip.empty? }
            fail!(key, "must be a list of strings")
          end
          value
        end

        def optional_fraction(key)
          value = @value[key]
          return nil if value.nil?

          fail!(key, "must be a number between 0 and 1 (got #{value.inspect})") unless value.is_a?(Numeric) &&
                                                                                       value.positive? && value <= 1
          value.to_f
        end

        def fail!(key, message)
          field = key ? join(key) : @path
          raise ConfigError, field ? "#{@file}: #{field} #{message}" : "#{@file}: #{message}"
        end

        private

        def join(key) = [@path, key].compact.join(".")
      end
    end
  end
end
