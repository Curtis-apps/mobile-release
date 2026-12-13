# frozen_string_literal: true

require_relative "base"

module Fastlane
  module MobileRelease
    module Adapters
      # Flutter: the version name comes from pubspec.yaml; the build number, flavor, entry point
      # and the environment's config file (--dart-define-from-file) from release.yml.
      #
      # iOS goes through `flutter build ios --config-only` and then `xcodebuild archive` with the
      # API key, because `flutter build xcarchive` cannot pass the key.
      class Flutter < Base
        def archive_ios(app:, environment:, build_number:, key:)
          ios = require_platform(app, :ios)
          flavor = app.flavor_for(environment.name)
          run!(["flutter", "build", "ios", "--config-only", *flutter_args(flavor, environment, build_number)])
          scheme = ios.scheme || flavor || "Runner"
          xcodebuild_archive(container: container(ios.project), scheme: scheme,
                             configuration: ios.configuration || (flavor ? "Release-#{flavor}" : "Release"),
                             archive_path: path("build", "ios", "archive", "#{scheme}.xcarchive"),
                             team_id: ios.team_id, key: key)
        end

        def build_android(app:, environment:, build_number:, format:)
          require_platform(app, :android)
          flavor = app.flavor_for(environment.name)
          run!(["flutter", "build", format == :aab ? "appbundle" : "apk",
                *flutter_args(flavor, environment, build_number)])
          if format == :aab
            newest("build/app/outputs/bundle/#{flavor ? "#{flavor}Release" : 'release'}/*.aab", "app bundle")
          else
            newest("build/app/outputs/flutter-apk/app-#{"#{flavor.downcase}-" if flavor}release.apk", "APK")
          end
        end

        private

        def flutter_args(flavor, environment, build_number)
          args = ["--release", "--build-number=#{build_number}"]
          args << "--flavor=#{flavor}" if flavor
          args << "--target=#{environment.target}" if environment.target
          args << "--dart-define-from-file=#{environment.config}" if environment.config
          args
        end

        def container(project)
          workspace = path(project, "Runner.xcworkspace")
          return ["-workspace", workspace] if File.directory?(workspace)

          ["-project", path(project, "Runner.xcodeproj")]
        end
      end
    end
  end
end
