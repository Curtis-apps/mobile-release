# frozen_string_literal: true

RSpec.describe Fastlane::MobileRelease::ScreenshotGallery do
  def gallery_for(diff)
    shell = Fastlane::MobileRelease::Shell.new(runner: lambda { |_|
      Fastlane::MobileRelease::Shell::Result.new(status: 0, output: diff)
    })
    described_class.new(shell: shell).markdown(dir: "store/example/screenshots", base: "origin/main", head: "abc123",
                                               repo: "owner/app")
  end

  it "shows each changed image before and after, and skips files that are not images" do
    markdown = gallery_for(<<~DIFF)
      M\tstore/example/screenshots/ios/en-US/01_dashboard.png
      A\tstore/example/screenshots/ios/en-US/02_sector.png
      D\tstore/example/screenshots/ios/en-US/03_old.png
      M\tstore/example/screenshots/notes.txt
    DIFF

    expect(markdown.lines.size).to eq(7)
    expect(markdown).to include("| `ios/en-US/01_dashboard.png` | changed | " \
                                "<img src=\"https://github.com/owner/app/blob/origin/main/store/example/screenshots/ios/en-US/01_dashboard.png?raw=true\"")
    expect(markdown).to include("| `ios/en-US/02_sector.png` | added |  | <img src=\"https://github.com/owner/app/blob/abc123/")
    expect(markdown).to include("| `ios/en-US/03_old.png` | removed | <img")
  end

  it "says when nothing changed" do
    expect(gallery_for("")).to eq("No store screenshot changed.")
  end
end
