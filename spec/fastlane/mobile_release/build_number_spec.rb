# frozen_string_literal: true

require "json"

RSpec.describe Fastlane::MobileRelease::BuildNumber do
  let(:recorded) { JSON.parse(File.read(File.expand_path("../../fixtures/store_build_numbers.json", __dir__))) }
  let(:query) do
    described_class::StoreQuery.new(
      testflight: ->(bundle_id, _key) { recorded.dig("testflight", bundle_id) },
      play: ->(package, track, _key) { recorded.dig("play", package, track) }
    )
  end
  let(:examples) { File.expand_path("../../../examples", __dir__) }
  let(:env) do
    { "ASC_KEY_ID" => "K", "ASC_ISSUER_ID" => "I", "ASC_KEY_CONTENT" => "pem", "PLAY_JSON_KEY" => "{}" }
  end
  let(:action) { Fastlane::Actions::MobileReleaseBuildNumberAction }

  def run(environment, extra_env = {})
    action.run({ app: "example", environment: environment, config_path: File.join(examples, "flutter/release.yml") },
               query: query, env: env.merge(extra_env))
  end

  describe ".next_store" do
    it "is one above the highest number either store has" do
      expect(described_class.next_store(testflight: 2047, play: [2051, 2049, 2031])).to eq(2052)
    end

    it "starts at 1 for an app no store has seen" do
      expect(described_class.next_store(testflight: nil, play: [])).to eq(1)
    end
  end

  describe ".epoch_minutes" do
    it "counts minutes since epoch" do
      expect(described_class.epoch_minutes(Time.at(120_000))).to eq(2000)
    end
  end

  describe "StoreQuery" do
    it "collects version codes across every Play track" do
      expect(query.play_codes("com.example.app", "{}")).to contain_exactly(2051, 2049, 2050, 2031)
    end
  end

  describe "the fastlane action" do
    it "uses both stores for production" do
      expect(run("production")).to eq(2052)
    end

    it "stores the number for later actions" do
      run("production")

      expect(Fastlane::Actions.lane_context[Fastlane::Actions::SharedValues::MOBILE_RELEASE_BUILD_NUMBER]).to eq(2052)
    end

    it "uses minutes since epoch when no store is involved" do
      allow(described_class).to receive(:epoch_minutes).and_return(29_500_000)

      expect(run("staging")).to eq(29_500_000)
    end

    it "prefers a number pinned for the whole release" do
      expect(run("production", "MOBILE_RELEASE_BUILD_NUMBER" => "3000")).to eq(3000)
    end

    it "rejects a pinned number that is not a positive integer" do
      expect { run("production", "MOBILE_RELEASE_BUILD_NUMBER" => "12a") }
        .to raise_error(FastlaneCore::Interface::FastlaneError, /must be a positive integer/)
    end

    it "names missing store credentials" do
      expect { run("production", "PLAY_JSON_KEY" => nil) }
        .to raise_error(FastlaneCore::Interface::FastlaneError, /PLAY_JSON_KEY/)
    end
  end
end
