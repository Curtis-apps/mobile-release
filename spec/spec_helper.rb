# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))

require "fastlane"
require "fastlane/plugin/mobile_release"

# fastlane prints to stdout through UI; keep specs quiet.
Fastlane.load_actions
FastlaneCore::Globals.verbose = false

RSpec.configure do |config|
  config.disable_monkey_patching!
  config.order = :random
  Kernel.srand config.seed
end

Dir[File.expand_path("support/**/*.rb", __dir__)].each { |f| require f }
require "fastlane/plugin/mobile_release/cli"
