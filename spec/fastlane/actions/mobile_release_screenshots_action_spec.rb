# frozen_string_literal: true

require "tmpdir"

RSpec.describe Fastlane::Actions::MobileReleaseScreenshotsAction do
  let(:config_path) { File.expand_path("../../../examples/flutter/release.yml", __dir__) }

  def params(step, raw_dir)
    { step: step, app: "example", platform: "all", raw_dir: raw_dir, config_path: config_path }
  end

  it "composes the raw images captured earlier, for every platform of the app" do
    Dir.mktmpdir do |raw|
      %w[ios android].each do |platform|
        FileUtils.mkdir_p(File.join(raw, platform, "en-US"))
        File.write(File.join(raw, platform, "en-US", "01_dashboard.png"), "png")
      end
      composer = instance_double(Fastlane::MobileRelease::ScreenshotComposer, compose: ["a.png"])

      described_class.run(params("compose", raw), composer: composer)

      expect(composer).to have_received(:compose).with(
        "ios" => { "en-US" => ["#{raw}/ios/en-US/01_dashboard.png"] },
        "android" => { "en-US" => ["#{raw}/android/en-US/01_dashboard.png"] }
      )
    end
  end

  it "captures then composes for all" do
    capture = instance_double(Fastlane::MobileRelease::ScreenshotCapture,
                              capture: { "ios" => { "en-US" => ["x.png"] } })
    composer = instance_double(Fastlane::MobileRelease::ScreenshotComposer, compose: ["y.png"])

    expect(described_class.run(params("all", "raw"), capture: capture, composer: composer)).to eq(["y.png"])
    expect(capture).to have_received(:capture).with(app_name: "example", platforms: %w[ios android], out: "raw")
  end

  it "asks for a capture first when there is nothing to compose" do
    expect { described_class.run(params("compose", Dir.mktmpdir)) }
      .to raise_error(FastlaneCore::Interface::FastlaneError, /run the capture step first/)
  end
end
