# frozen_string_literal: true

require_relative "base"

module Fastlane
  module MobileRelease
    module Adapters
      # Compose Multiplatform: the version name comes from release.yml. The environment's config
      # is a properties file (key=value); every entry goes to Gradle as -Pkey=value and to
      # xcodebuild as a build setting, next to versionCode/versionName and
      # CURRENT_PROJECT_VERSION/MARKETING_VERSION. The app's Gradle and xcconfig read them
      # (see examples/cmp/README.md).
      class Cmp < Base
        def archive_ios(app:, environment:, build_number:, key:, signing: nil)
          raise BuildError, "manual iOS signing is only supported for the flutter framework" if signing

          ios = require_platform(app, :ios)
          spec = path(ios.project, "project.yml")
          run!(["xcodegen", "generate", "--spec", spec]) if File.file?(spec)
          scheme = ios.scheme || "iosApp"
          settings = ["CURRENT_PROJECT_VERSION=#{build_number}", "MARKETING_VERSION=#{config.version}",
                      *properties(environment).map { |k, v| "#{k}=#{v}" }]
          xcodebuild_archive(container: container(ios.project), scheme: scheme,
                             configuration: ios.configuration || "Release",
                             archive_path: path("build", "ios", "archive", "#{scheme}.xcarchive"),
                             team_id: ios.team_id, key: key, settings: settings)
        end

        def build_android(app:, environment:, build_number:, format:)
          android = require_platform(app, :android)
          flavor = app.flavor_for(environment.name)
          gradlew = path("gradlew")
          raise BuildError, "no Gradle wrapper at #{gradlew}" unless File.file?(gradlew)

          task = "#{format == :aab ? 'bundle' : 'assemble'}#{capitalize(flavor)}Release"
          run!([gradlew, "#{gradle_path(android.module_name)}:#{task}", "-PversionCode=#{build_number}",
                "-PversionName=#{config.version}", *properties(environment).map { |k, v| "-P#{k}=#{v}" }])
          artifact(android.module_name, flavor, format)
        end

        def debug_build(platform:, app:, environment:)
          platform.to_s == "ios" ? simulator_app(app, environment) : debug_apk(app, environment)
        end

        private

        def simulator_app(app, environment)
          ios = require_platform(app, :ios)
          spec = path(ios.project, "project.yml")
          run!(["xcodegen", "generate", "--spec", spec]) if File.file?(spec)
          derived = path("build", "ios", "simulator")
          run!(["xcodebuild", "build", *container(ios.project), "-scheme", ios.scheme || "iosApp",
                "-configuration", "Debug", "-sdk", "iphonesimulator", "-destination", "generic/platform=iOS Simulator",
                "-derivedDataPath", derived, "CODE_SIGNING_ALLOWED=NO", "MARKETING_VERSION=#{config.version}",
                *properties(environment).map { |k, v| "#{k}=#{v}" }])
          newest("build/ios/simulator/Build/Products/Debug-iphonesimulator/*.app", "simulator app")
        end

        def debug_apk(app, environment)
          android = require_platform(app, :android)
          flavor = app.flavor_for(environment.name)
          run!([path("gradlew"), "#{gradle_path(android.module_name)}:assemble#{capitalize(flavor)}Debug",
                "-PversionName=#{config.version}", *properties(environment).map { |k, v| "-P#{k}=#{v}" }])
          newest("#{android.module_name}/build/outputs/apk/#{"#{flavor}/" if flavor}debug/*.apk", "debug APK")
        end

        # A module given as a folder ("apps/android") is the Gradle project ":apps:android".
        def gradle_path(module_name) = ":#{module_name.delete_prefix(':').tr('/', ':')}"

        def artifact(module_name, flavor, format)
          if format == :aab
            variant = flavor ? "#{flavor}Release" : "release"
            newest("#{module_name}/build/outputs/bundle/#{variant}/*.aab", "app bundle")
          else
            newest("#{module_name}/build/outputs/apk/#{"#{flavor}/" if flavor}release/*.apk", "APK")
          end
        end

        # key=value lines; blank lines and # or ! comments are skipped.
        def properties(environment)
          return {} unless environment.config

          file = path(environment.config)
          unless File.file?(file)
            raise BuildError, "#{config.path}: environments.#{environment.name}.config #{file} not found"
          end

          File.readlines(file, chomp: true).reject { |line| comment?(line) }.to_h { |line| property(file, line) }
        end

        def comment?(line) = line.strip.empty? || line.lstrip.start_with?("#", "!")

        def property(file, line)
          key, value = line.split("=", 2)
          raise BuildError, "#{file}: '#{line}' is not key=value" if value.nil? || key.strip.empty?

          [key.strip, value.strip]
        end

        def container(project)
          workspace = Dir[path(project, "*.xcworkspace")].min
          return ["-workspace", workspace] if workspace

          xcodeproj = Dir[path(project, "*.xcodeproj")].min
          raise BuildError, "no .xcworkspace or .xcodeproj in #{path(project)}" unless xcodeproj

          ["-project", xcodeproj]
        end

        def capitalize(flavor) = flavor ? flavor[0].upcase + flavor[1..] : ""
      end
    end
  end
end
