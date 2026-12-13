# frozen_string_literal: true

RSpec.describe Fastlane::Actions::MobileReleasePromoteAction do
  let(:cmp) { File.expand_path("../../../examples/cmp/release.yml", __dir__) }
  let(:env) { { "PLAY_JSON_KEY" => "{}", "ASC_KEY_ID" => "K", "ASC_ISSUER_ID" => "I", "ASC_KEY_CONTENT" => "pem" } }
  let(:sent) { [] }

  def promote(**params)
    described_class.run({ app: "north", config_path: cmp, from: nil, rollout: nil, version: nil, build_number: nil }
                          .merge(params),
                        play: ->(o) { sent << o }, deliver: ->(o) { sent << o }, env: env)
  end

  it "promotes the configured track to production at the configured rollout" do
    promote(platform: "android")

    expect(sent.first).to include(package_name: "com.example.north", track: "beta", track_promote_to: "production",
                                  track_promote_release_status: "inProgress", rollout: "0.2", skip_upload_aab: true)
  end

  it "completes the rollout when asked for all users" do
    promote(platform: "android", from: "internal", rollout: 1.0)

    expect(sent.first).to include(track: "internal", track_promote_release_status: "completed")
  end

  it "submits an iOS build for review without releasing it" do
    promote(platform: "ios", version: "1.2.0", build_number: 2052)

    expect(sent.first).to include(app_identifier: "com.example.north", app_version: "1.2.0", build_number: "2052",
                                  submit_for_review: true, automatic_release: false, skip_binary_upload: true)
  end

  it "needs a version and a build for iOS" do
    expect do
      promote(platform: "ios")
    end.to raise_error(FastlaneCore::Interface::FastlaneError, /version and build_number/)
  end
end
