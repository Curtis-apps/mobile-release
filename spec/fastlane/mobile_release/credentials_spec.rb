# frozen_string_literal: true

require "tmpdir"

RSpec.describe Fastlane::MobileRelease::Credentials do
  let(:pem) { "-----BEGIN PRIVATE KEY-----\nabc\n-----END PRIVATE KEY-----\n" }

  describe ".app_store_connect" do
    it "reads ids and a bare .p8 from the environment" do
      key = described_class.app_store_connect("ASC_KEY_ID" => "KEY1", "ASC_ISSUER_ID" => "ISS",
                                              "ASC_KEY_CONTENT" => pem)

      expect(key.fastlane_api_key).to include(key_id: "KEY1", issuer_id: "ISS", key: pem, is_key_content_base64: false)
    end

    it "reads everything from JSON content" do
      json = { key_id: "KEY2", issuer_id: "ISS2", key: pem }.to_json
      key = described_class.app_store_connect("ASC_KEY_CONTENT" => json)

      expect([key.key_id, key.issuer_id, key.content]).to eq(["KEY2", "ISS2", pem])
    end

    it "reads the key from ASC_KEY_PATH" do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, "k.p8"), pem)
        key = described_class.app_store_connect("ASC_KEY_ID" => "K", "ASC_ISSUER_ID" => "I",
                                                "ASC_KEY_PATH" => File.join(dir, "k.p8"))

        expect(key.content).to eq(pem)
      end
    end

    it "names the missing variables" do
      expect { described_class.app_store_connect("ASC_KEY_CONTENT" => pem) }
        .to raise_error(Fastlane::MobileRelease::CredentialsError,
                        "App Store Connect key: set ASC_KEY_ID and ASC_ISSUER_ID")
    end

    it "never prints the key" do
      key = described_class.app_store_connect("ASC_KEY_ID" => "KEY1", "ASC_ISSUER_ID" => "ISS",
                                              "ASC_KEY_CONTENT" => pem)

      expect([key.inspect, key.to_s]).to all(eq("#<AppStoreConnectKey KEY1>"))
    end

    it "writes a private key file for xcodebuild and removes it" do
      key = described_class.app_store_connect("ASC_KEY_ID" => "KEY1", "ASC_ISSUER_ID" => "ISS",
                                              "ASC_KEY_CONTENT" => pem)
      seen = nil
      key.with_key_file do |path|
        seen = path
        expect(File.basename(path)).to eq("AuthKey_KEY1.p8")
        expect(File.stat(path).mode & 0o777).to eq(0o600)
        expect(File.read(path)).to eq(pem)
      end

      expect(File.exist?(seen)).to be(false)
    end
  end

  describe ".play_json_key" do
    it "takes the content" do
      key = described_class.play_json_key("PLAY_JSON_KEY" => '{"type":"service_account"}')

      expect(key).to include("service_account")
    end

    it "reads a path" do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, "play.json"), "{}")

        expect(described_class.play_json_key("PLAY_JSON_KEY_PATH" => File.join(dir, "play.json"))).to eq("{}")
      end
    end

    it "rejects missing and non-JSON keys" do
      expect { described_class.play_json_key({}) }
        .to raise_error(Fastlane::MobileRelease::CredentialsError, /set PLAY_JSON_KEY or PLAY_JSON_KEY_PATH/)
      expect { described_class.play_json_key("PLAY_JSON_KEY" => "nope") }
        .to raise_error(Fastlane::MobileRelease::CredentialsError, /not JSON/)
    end
  end
end
