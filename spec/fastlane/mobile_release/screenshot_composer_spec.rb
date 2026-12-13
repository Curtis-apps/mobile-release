# frozen_string_literal: true

require "tmpdir"

RSpec.describe Fastlane::MobileRelease::ScreenshotComposer do
  let(:example_listing) { File.expand_path("../../../examples/flutter/store/example", __dir__) }
  let(:chrome) { "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" }

  def png_size(file)
    File.binread(file, 24)[16, 8].unpack("NN")
  end

  def with_listing
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(example_listing, File.join(dir, "listing"))
      raw = File.join(dir, "01_dashboard.png")
      File.binwrite(raw, "\x89PNG\r\n\x1a\n")
      yield File.join(dir, "listing"), raw
    end
  end

  # A Chrome stand-in that writes the file it is asked for and records the window size.
  def fake_chrome
    calls = []
    runner = lambda do |command|
      calls << command
      out = command.find { |a| a.start_with?("--screenshot=") }&.delete_prefix("--screenshot=")
      File.write(out, "png") if out
      Fastlane::MobileRelease::Shell::Result.new(status: 0, output: "")
    end
    [Fastlane::MobileRelease::Shell.new(runner: runner), calls]
  end

  it "writes deliver's and supply's layouts, with the feature graphic for Google Play" do
    with_listing do |listing, raw|
      shell, calls = fake_chrome
      composer = described_class.new(listing_dir: listing, accent: "#2E7D32", shell: shell,
                                     env: { "CHROME_PATH" => "/bin/sh" })
      written = composer.compose("ios" => { "es-ES" => [raw] }, "android" => { "es-ES" => [raw] })

      expect(written.map { |f| f.delete_prefix("#{listing}/") }).to eq(
        ["screenshots/ios/es-ES/01_dashboard.png",
         "screenshots/android/es-ES/images/phoneScreenshots/01_dashboard.png",
         "screenshots/android/es-ES/images/featureGraphic.png"]
      )
      expect(calls.map { |c| c.find { |a| a.start_with?("--window-size=") } })
        .to eq(%w[--window-size=1320,2868 --window-size=1080,1920 --window-size=1024,500])
    end
  end

  it "puts the locale's caption on a tint of the accent, escaped" do
    composer = described_class.new(listing_dir: example_listing, accent: "#2E7D32")
    page = composer.html("/raw/01.png", "Water & feed <fast>", 1320, 2868)

    expect(page).to include("Water &amp; feed &lt;fast&gt;", "color:#2E7D32", "background:#e6efe6",
                            "file:///raw/01.png")
  end

  it "names a screenshot that has no caption" do
    with_listing do |listing, raw|
      shell, = fake_chrome
      other = File.join(File.dirname(raw), "02_settings.png")
      FileUtils.cp(raw, other)

      expect do
        described_class.new(listing_dir: listing, accent: "#2E7D32", shell: shell, env: { "CHROME_PATH" => "/bin/sh" })
                       .compose("ios" => { "en-US" => [other] })
      end.to raise_error(Fastlane::MobileRelease::BuildError, %r{en-US/screenshots.yml: no caption for 02_settings})
    end
  end

  it "renders at each store's exact size with real Chrome",
     if: File.executable?("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome") do
    with_listing do |listing, raw|
      written = described_class.new(listing_dir: listing, accent: "#2E7D32")
                               .compose("ios" => { "en-US" => [raw] }, "android" => { "en-US" => [raw] })

      expect(written.map { |f| png_size(f) }).to eq([[1320, 2868], [1080, 1920], [1024, 500]])
    end
  end
end
