# frozen_string_literal: true

require "tmpdir"

RSpec.describe Fastlane::MobileRelease::Listing do
  let(:example_root) { File.expand_path("../../../examples/flutter", __dir__) }
  let(:listing) { described_class.load(example_root, "example") }
  let(:env) { { "APP_REVIEW_DEMO_PASSWORD" => "s3cret" } }

  def copy_of_example(dir)
    FileUtils.cp_r(File.join(example_root, "store"), dir)
    File.join(dir, "store", "example")
  end

  it "loads every locale with its texts and the app-level files" do
    expect(listing.locales.map(&:code)).to eq(%w[en-US es-ES])
    expect(listing.locales.first.texts.keys).to include("name", "subtitle", "description", "keywords", "release_notes")
    expect(listing.urls["privacy"]).to eq("https://example.com/privacy")
    expect(listing.ios_categories).to eq("primary" => "UTILITIES", "secondary" => "LIFESTYLE")
    expect(listing.problems).to eq([])
  end

  it "writes deliver's layout, with the demo password from the environment" do
    Dir.mktmpdir do |out|
      listing.write_deliver(out, env: env)

      expect(File.read(File.join(out, "en-US/name.txt"))).to eq("Example\n")
      expect(File.read(File.join(out, "es-ES/privacy_url.txt"))).to eq("https://example.com/privacy\n")
      expect(File.read(File.join(out, "primary_category.txt"))).to eq("UTILITIES\n")
      expect(File.read(File.join(out, "review_information/demo_password.txt"))).to eq("s3cret\n")
      expect(File).not_to exist(File.join(out, "en-US/short_description.txt"))
    end
  end

  it "writes supply's layout with release notes as changelogs" do
    Dir.mktmpdir do |out|
      listing.write_supply(out)

      expect(File.read(File.join(out, "en-US/title.txt"))).to eq("Example\n")
      expect(File.read(File.join(out, "es-ES/full_description.txt"))).to start_with("Ejemplo muestra")
      expect(File.read(File.join(out, "es-ES/changelogs/default.txt"))).to include("Emparejado")
      expect(File).not_to exist(File.join(out, "en-US/keywords.txt"))
    end
  end

  it "maps locale codes that differ on Google Play" do
    Dir.mktmpdir do |dir|
      store = copy_of_example(dir)
      FileUtils.mv(File.join(store, "es-ES"), File.join(store, "es-MX"))
      Dir.mktmpdir do |out|
        described_class.new(store).write_supply(out)

        expect(Dir.children(out)).to contain_exactly("en-US", "es-419")
      end
    end
  end

  it "reports every text over a store limit, naming the store" do
    Dir.mktmpdir do |dir|
      store = copy_of_example(dir)
      File.write(File.join(store, "en-US/release_notes.txt"), "x" * 600)
      File.write(File.join(store, "es-ES/subtitle.txt"), "y" * 31)

      expect(described_class.new(store).problems).to contain_exactly(
        "en-US/release_notes.txt: 600 characters, Google Play allows 500",
        "es-ES/subtitle.txt: 31 characters, App Store allows 30"
      )
    end
  end

  it "refuses to write a layout while a text is over its limit" do
    Dir.mktmpdir do |dir|
      store = copy_of_example(dir)
      File.write(File.join(store, "en-US/name.txt"), "z" * 31)

      expect { Dir.mktmpdir { |out| described_class.new(store).write_supply(out) } }
        .to raise_error(Fastlane::MobileRelease::ListingError, /name.txt: 31 characters/)
    end
  end

  it "rejects unknown files and keys" do
    Dir.mktmpdir do |dir|
      store = copy_of_example(dir)
      File.write(File.join(store, "en-US/title.txt"), "Example")

      expect { described_class.new(store) }
        .to raise_error(Fastlane::MobileRelease::ListingError, /unknown file title.txt/)
    end
  end

  it "needs the demo password variable it names" do
    expect { Dir.mktmpdir { |out| listing.write_deliver(out, env: {}) } }
      .to raise_error(Fastlane::MobileRelease::ListingError, /APP_REVIEW_DEMO_PASSWORD .* not set/)
  end

  it "says where the listing should be" do
    expect { described_class.load("/nonexistent", "example") }
      .to raise_error(Fastlane::MobileRelease::ListingError, %r{/nonexistent/store/example: no store listing})
  end
end
