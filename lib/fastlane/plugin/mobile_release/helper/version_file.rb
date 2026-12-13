# frozen_string_literal: true

module Fastlane
  module MobileRelease
    # The version name a release bumps: pubspec.yaml for Flutter (the +build suffix is kept; the
    # build number comes from the stores anyway), release.yml for Compose Multiplatform.
    class VersionFile
      PARTS = %w[major minor patch].freeze

      def initialize(config, root: File.dirname(File.expand_path(config.path)))
        @config = config
        @root = root
      end

      def path = File.join(@root, @config.framework == "flutter" ? "pubspec.yaml" : File.basename(@config.path))

      def current
        match = File.read(path).match(/^version:\s*["']?(\d+\.\d+\.\d+)/)
        raise BuildError, "#{path}: no version: x.y.z line" unless match

        match[1]
      end

      # Writes and returns the bumped version.
      def bump(part)
        raise BuildError, "bump must be one of #{PARTS.join(', ')} (got '#{part}')" unless PARTS.include?(part)

        major, minor, patch = current.split(".").map(&:to_i)
        version = case part
                  when "major" then "#{major + 1}.0.0"
                  when "minor" then "#{major}.#{minor + 1}.0"
                  else "#{major}.#{minor}.#{patch + 1}"
                  end
        File.write(path, File.read(path).sub(/^(version:\s*["']?)\d+\.\d+\.\d+/, "\\1#{version}"))
        version
      end
    end
  end
end
