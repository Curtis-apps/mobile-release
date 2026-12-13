# frozen_string_literal: true

require "tmpdir"

RSpec.describe Fastlane::Actions::MobileReleaseFirebaseAction do
  let(:config_path) { File.expand_path("../../../examples/flutter/release.yml", __dir__) }
  let(:env) { { "FIREBASE_SERVICE_ACCOUNT" => '{"type":"service_account"}' } }
  let(:sent) { [] }

  def send_file(name, environment: "staging")
    Dir.mktmpdir do |dir|
      file = File.join(dir, name)
      File.write(file, "binary")
      described_class.run({ environment: environment, file: file, app_id: "1:123:android:abc",
                            notes: "Build 2052", config_path: config_path },
                          distributor: ->(options) { sent << options }, env: env)
    end
  end

  it "sends an APK to the environment's groups with notes" do
    send_file("app.apk")

    expect(sent.first).to include(app: "1:123:android:abc", groups: "testers", release_notes: "Build 2052",
                                  android_artifact_type: "APK",
                                  service_credentials_json_data: '{"type":"service_account"}')
  end

  it "sends an IPA as an iOS build" do
    send_file("App.ipa")

    expect(sent.first).to include(:ipa_path)
    expect(sent.first).not_to include(:android_artifact_path)
  end

  it "finds the app's Firebase id in release.yml when none is given" do
    Dir.mktmpdir do |dir|
      data = YAML.safe_load_file(config_path)
      data["environments"]["staging"]["firebase"]["app_ids"] = { "example" => { "android" => "1:9:android:z" } }
      path = File.join(dir, "release.yml")
      File.write(path, data.to_yaml)
      apk = File.join(dir, "app.apk")
      File.write(apk, "binary")
      described_class.run({ environment: "staging", app: "example", file: apk, app_id: nil, notes: nil,
                            config_path: path }, distributor: ->(options) { sent << options }, env: env)

      expect(sent.first).to include(app: "1:9:android:z")
    end
  end

  it "rejects other files" do
    expect { send_file("app.zip") }.to raise_error(FastlaneCore::Interface::FastlaneError, /\.ipa, \.apk or \.aab/)
  end

  it "refuses an environment with no Firebase groups" do
    expect { send_file("app.apk", environment: "production") }
      .to raise_error(FastlaneCore::Interface::FastlaneError, /firebase.groups is empty/)
  end

  it "names the missing service account" do
    env.delete("FIREBASE_SERVICE_ACCOUNT")

    expect { send_file("app.apk") }.to raise_error(FastlaneCore::Interface::FastlaneError, /FIREBASE_SERVICE_ACCOUNT/)
  end
end
