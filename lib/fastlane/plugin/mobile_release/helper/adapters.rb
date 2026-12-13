# frozen_string_literal: true

require_relative "adapters/base"
require_relative "adapters/flutter"
require_relative "adapters/cmp"

module Fastlane
  module MobileRelease
    # The build adapter for release.yml's framework.
    module Adapters
      def self.for(config, **)
        case config.framework
        when "flutter" then Flutter.new(config, **)
        when "cmp" then Cmp.new(config, **)
        else raise BuildError, "#{config.path}: no build adapter for '#{config.framework}'"
        end
      end
    end
  end
end
