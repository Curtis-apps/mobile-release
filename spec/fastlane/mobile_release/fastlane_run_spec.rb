# frozen_string_literal: true

require "tmpdir"

# fastlane's built-in actions read their params through FastlaneCore::Configuration
# (`values.specified?`, verify blocks); a plain Hash fails at upload time, as TestFlight did in CI.
RSpec.describe Fastlane::MobileRelease::FastlaneRun do
  it "hands the action a FastlaneCore::Configuration built from its own options" do
    received = nil
    action = Class.new do
      define_singleton_method(:available_options) do
        [FastlaneCore::ConfigItem.new(key: :name, description: "name")]
      end
      define_singleton_method(:run) { |params| received = params }
    end

    described_class.call(action, name: "Homer")

    expect(received).to be_a(FastlaneCore::Configuration)
    expect(received[:name]).to eq("Homer")
  end

  it "builds a valid upload_to_testflight configuration from the TestFlight options" do
    Dir.mktmpdir do |dir|
      ipa = File.join(dir, "App.ipa")
      File.write(ipa, "")
      ios = Struct.new(:bundle_id).new("com.example.app")
      key = Struct.new(:fastlane_api_key).new({ key_id: "K", issuer_id: "I", key: "-----BEGIN PRIVATE KEY-----" })
      options = Fastlane::Actions::MobileReleaseTestflightAction.upload_options(
        { ipa: ipa, processing_timeout: 1800, changelog: "Fixes" }, ios, [], key
      )

      config = FastlaneCore::Configuration.create(Fastlane::Actions::UploadToTestflightAction.available_options,
                                                  options)

      expect(config.values(ask: false)).to include(ipa: ipa, app_identifier: "com.example.app", skip_submission: true)
    end
  end
end
