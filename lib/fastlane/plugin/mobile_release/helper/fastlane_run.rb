# frozen_string_literal: true

module Fastlane
  module MobileRelease
    # Runs one of fastlane's built-in actions from plugin code. Those actions read their params
    # through FastlaneCore::Configuration (`values.specified?`, verify blocks), so a plain Hash
    # fails at upload time; build the configuration from the action's own options first.
    module FastlaneRun
      def self.call(action, options)
        action.run(FastlaneCore::Configuration.create(action.available_options, options))
      end
    end
  end
end
