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
        def archive_ios(app:, environment:, build_number:, key:, signing: nil)
          ios = require_platform(app, :ios)
          flavor = app.flavor_for(environment.name)
          run!(["flutter", "build", "ios", "--config-only", *flutter_args(flavor, environment, build_number)])
          scheme = ios.scheme || flavor || "Runner"
          configuration = ios.configuration || (flavor ? "Release-#{flavor}" : "Release")
          apply_signing(signing, ios, configuration)
          xcodebuild_archive(container: container(ios.project), scheme: scheme, configuration: configuration,
                             archive_path: path("build", "ios", "archive", "#{scheme}.xcarchive"),
                             team_id: ios.team_id, key: key, signing: signing)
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

        def debug_build(platform:, app:, environment:)
          require_platform(app, platform.to_sym)
          flavor = app.flavor_for(environment.name)
          # No --release and no --build-number: a debug build keeps the pubspec number, which the backend
          # minimum-version check of a real environment accepts (a fixed 1 is refused as outdated).
          args = flutter_args(flavor, environment, 1).drop(2)
          if platform.to_s == "ios"
            run!(["flutter", "build", "ios", "--simulator", "--debug", *args])
            newest("build/ios/iphonesimulator/*.app", "simulator app")
          else
            run!(["flutter", "build", "apk", "--debug", *args])
            newest("build/app/outputs/flutter-apk/app-#{"#{flavor.downcase}-" if flavor}debug.apk", "debug APK")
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

        def apply_signing(signing, ios, configuration)
          signing&.apply(project: path(ios.project, "Runner.xcodeproj"), configuration: configuration,
                         team_id: ios.team_id)
        rescue SigningError => e
          raise BuildError, e.message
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
