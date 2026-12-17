# frozen_string_literal: true

require "open3"
require "rbconfig"

# spec_helper calls Fastlane.load_actions, so an in-process spec cannot see whether the CLI
# loads fastlane's built-in actions itself. Without a Fastfile nothing else does, and ship
# failed in CI with "uninitialized constant ... UploadToPlayStoreAction".
RSpec.describe Fastlane::MobileRelease::CLI do
  it "loads the fastlane built-in actions the plugin calls, in a fresh process" do
    lib = File.expand_path("../../../lib", __dir__)
    script = <<~RUBY
      require "fastlane/plugin/mobile_release/cli"
      missing = %w[UploadToPlayStoreAction UploadToTestflightAction DeliverAction
                   LatestTestflightBuildNumberAction GooglePlayTrackVersionCodesAction]
                .reject { |name| Fastlane::Actions.const_defined?(name, false) }
      puts missing.join(",")
      exit(missing.empty? ? 0 : 1)
    RUBY
    out, status = Open3.capture2e(RbConfig.ruby, "-I", lib, "-e", script)
    expect(status.success?).to be(true), "not loaded: #{out.lines.last}"
  end
end
