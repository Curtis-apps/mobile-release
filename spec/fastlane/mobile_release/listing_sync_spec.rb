# frozen_string_literal: true

RSpec.describe Fastlane::MobileRelease::ListingSync do
  let(:listing) { Fastlane::MobileRelease::Listing.load(File.expand_path("../../../examples/flutter", __dir__), "example") }
  let(:key) do
    Fastlane::MobileRelease::Credentials::AppStoreConnectKey.new(key_id: "K", issuer_id: "I", content: "pem")
  end
  let(:env) { { "APP_REVIEW_DEMO_PASSWORD" => "s3cret" } }
  let(:uploads) { [] }

  # What the stores show today: the example listing exactly, read back the way the APIs return it.
  def store_texts(platform)
    Dir.mktmpdir do |out|
      platform == :ios ? listing.write_deliver(out, env: env) : listing.write_supply(out)
      fields = platform == :ios ? described_class::APP_STORE_FIELDS : described_class::PLAY_FIELDS
      Dir[File.join(out, "*/")].to_h do |dir|
        [File.basename(dir), fields.to_h do |f|
          [f, (File.read(File.join(dir, "#{f}.txt")).strip if File.file?(File.join(dir, "#{f}.txt")))]
        end]
      end
    end
  end

  def sync_with(ios_texts: store_texts(:ios), play_texts: store_texts(:android), states: {})
    app_store = instance_double(described_class::AppStoreConnect, texts: ios_texts, version_states: states)
    play = instance_double(described_class::GooglePlay, texts: play_texts)
    described_class.new(app_store: app_store, play: play, deliver: ->(o) { uploads << [:deliver, o] },
                        supply: ->(o) { uploads << [:supply, o] })
  end

  it "uploads nothing to the App Store when every text matches" do
    result = sync_with.sync_ios(listing, bundle_id: "com.example.app", version: "1.4.0", key: key, env: env)

    expect(result.uploaded?).to be(false)
    expect(uploads).to be_empty
  end

  it "uploads to the App Store when a text differs, and names it" do
    texts = store_texts(:ios)
    texts["es-ES"]["subtitle"] = "Otra cosa"

    result = sync_with(ios_texts: texts).sync_ios(listing, bundle_id: "com.example.app", version: "1.4.0", key: key,
                                                           env: env)

    expect(result.changes).to eq(["es-ES/subtitle"])
    expect(uploads.first.first).to eq(:deliver)
    expect(uploads.first.last).to include(app_identifier: "com.example.app", app_version: "1.4.0",
                                          skip_binary_upload: true, skip_screenshots: true, submit_for_review: false)
  end

  it "treats a locale the store does not have yet as a change" do
    texts = store_texts(:ios).except("es-ES")

    result = sync_with(ios_texts: texts).sync_ios(listing, bundle_id: "com.example.app", version: "1.4.0", key: key,
                                                           env: env)

    expect(result.changes).to include("es-ES/name", "es-ES/description")
  end

  it "refuses to edit a version that is in review" do
    texts = store_texts(:ios)
    texts["en-US"]["keywords"] = "old"

    expect do
      sync_with(ios_texts: texts, states: { "1.4.0" => "IN_REVIEW" })
        .sync_ios(listing, bundle_id: "com.example.app", version: "1.4.0", key: key, env: env)
    end.to raise_error(Fastlane::MobileRelease::ListingError,
                       "App Store version 1.4.0 is IN_REVIEW and cannot be edited")
    expect(uploads).to be_empty
  end

  it "uploads to Google Play only when a text differs, never the changelogs" do
    texts = store_texts(:android)
    texts["en-US"]["short_description"] = "Old text"

    result = sync_with(play_texts: texts).sync_android(listing, package: "com.example.app", json_key: "{}")

    expect(result.changes).to eq(["en-US/short_description"])
    expect(uploads.first.last).to include(package_name: "com.example.app", skip_upload_changelogs: true,
                                          skip_upload_aab: true, skip_upload_metadata: false)
  end

  it "ignores whitespace the APIs add or drop" do
    texts = store_texts(:android)
    texts["en-US"]["full_description"] = "#{texts['en-US']['full_description']}\r\n"

    expect(sync_with(play_texts: texts).sync_android(listing, package: "com.example.app",
                                                              json_key: "{}").changes).to eq([])
  end

  describe "the fastlane action" do
    let(:config_path) { File.expand_path("../../../examples/flutter/release.yml", __dir__) }

    it "syncs Google Play with the app's package" do
      sync = instance_double(described_class,
                             sync_android: described_class::Result.new(platform: "android", changes: []))

      Fastlane::Actions::MobileReleaseListingAction.run(
        { platform: "android", app: "example", version: nil, config_path: config_path },
        sync: sync, env: { "PLAY_JSON_KEY" => "{}" }
      )

      expect(sync).to have_received(:sync_android).with(anything, package: "com.example.app", json_key: "{}")
    end
  end
end
