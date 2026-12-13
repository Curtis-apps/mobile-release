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

  it "uploads with the stores' own checksum sync, so unchanged images are skipped" do
    sent = []
    env = { "ASC_KEY_ID" => "K", "ASC_ISSUER_ID" => "I", "ASC_KEY_CONTENT" => "pem", "PLAY_JSON_KEY" => "{}" }
    described_class.run(params("upload", "unused").merge(version: "1.4.0"),
                        uploader: ->(platform, options) { sent << [platform, options] }, env: env)

    expect(sent.map(&:first)).to eq(%w[ios android])
    expect(sent[0][1]).to include(app_identifier: "com.example.app", app_version: "1.4.0", sync_screenshots: true,
                                  overwrite_screenshots: false, skip_metadata: true, skip_binary_upload: true)
    expect(sent[0][1][:screenshots_path]).to end_with("store/example/screenshots/ios")
    expect(sent[1][1]).to include(package_name: "com.example.app", sync_image_upload: true, skip_upload_images: false,
                                  skip_upload_metadata: true, skip_upload_aab: true)
  end

  it "composes with the app's own accent when it has one" do
    data = YAML.safe_load_file(config_path)
    data["apps"]["example"]["accent"] = "#2E7D32"
    Dir.mktmpdir do |dir|
      path = File.join(dir, "release.yml")
      File.write(path, data.to_yaml)
      composer = described_class.composer_for(Fastlane::MobileRelease::Config.load(path), "example")

      expect(composer.instance_variable_get(:@accent)).to eq("#2E7D32")
    end
  end

  it "asks for a capture first when there is nothing to compose" do
    expect { described_class.run(params("compose", Dir.mktmpdir)) }
      .to raise_error(FastlaneCore::Interface::FastlaneError, /run the capture step first/)
  end
end
