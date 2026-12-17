# frozen_string_literal: true

require "tmpdir"

RSpec.describe Fastlane::MobileRelease::IosExport do
  let(:key) do
    Fastlane::MobileRelease::Credentials::AppStoreConnectKey.new(key_id: "KEY1", issuer_id: "ISS", content: "pem")
  end
  let(:result) { Fastlane::MobileRelease::Shell::Result }

  def shell_answering(*answers)
    calls = []
    runner = lambda do |command|
      calls << command
      answer = answers.shift
      FileUtils.touch(File.join(command[command.index("-exportPath") + 1], "App.ipa")) if answer.success?
      answer
    end
    [Fastlane::MobileRelease::Shell.new(runner: runner, sleeper: ->(_) {}), calls]
  end

  it "exports with the API key and automatic signing only" do
    Dir.mktmpdir do |dir|
      archive = File.join(dir, "App.xcarchive")
      Dir.mkdir(archive)
      shell, calls = shell_answering(result.new(status: 0, output: "** EXPORT SUCCEEDED **"))

      ipa = described_class.new(shell: shell).export(archive: archive, team_id: "ABCDE12345", key: key,
                                                     output_dir: File.join(dir, "ipa"))

      expect(ipa).to end_with("ipa/App.ipa")
      expect(calls.first).to include("-allowProvisioningUpdates", "-authenticationKeyID", "KEY1",
                                     "-authenticationKeyIssuerID", "ISS")
      expect(calls.first[calls.first.index("-authenticationKeyPath") + 1]).to end_with("AuthKey_KEY1.p8")
    end
  end

  it "exports with the installed profile and no Apple account when signing is manual" do
    Dir.mktmpdir do |dir|
      archive = File.join(dir, "App.xcarchive")
      Dir.mkdir(archive)
      shell, calls = shell_answering(result.new(status: 0, output: "** EXPORT SUCCEEDED **"))
      signing = instance_double(Fastlane::MobileRelease::ManualSigning,
                                provisioning_profiles: { "com.example.app" => "Example & Co PROD" })

      ipa = described_class.new(shell: shell).export(archive: archive, team_id: "ABCDE12345", key: nil,
                                                     signing: signing, output_dir: File.join(dir, "ipa"))

      expect(ipa).to end_with("ipa/App.ipa")
      expect(calls.first).to start_with("xcodebuild", "-exportArchive")
      expect(calls.first).not_to include("-allowProvisioningUpdates")
      plist = described_class.options_plist("ABCDE12345", "app-store-connect", signing)
      expect(plist).to include("<key>signingStyle</key><string>manual</string>",
                               "<key>com.example.app</key><string>Example &amp; Co PROD</string>")
    end
  end

  it "retries when Apple's provisioning service times out" do
    Dir.mktmpdir do |dir|
      archive = File.join(dir, "App.xcarchive")
      Dir.mkdir(archive)
      shell, calls = shell_answering(result.new(status: 65, output: "error: The request timed out."),
                                     result.new(status: 0, output: "** EXPORT SUCCEEDED **"))

      described_class.new(shell: shell).export(archive: archive, team_id: "T", key: key,
                                               output_dir: File.join(dir, "ipa"))

      expect(calls.size).to eq(2)
    end
  end

  it "fails at once on a real error, with the end of the output" do
    Dir.mktmpdir do |dir|
      archive = File.join(dir, "App.xcarchive")
      Dir.mkdir(archive)
      shell, calls = shell_answering(result.new(status: 70, output: "error: No profiles for 'com.example.app'"))

      expect do
        described_class.new(shell: shell).export(archive: archive, team_id: "T", key: key, output_dir: dir)
      end.to raise_error(Fastlane::MobileRelease::ExportError, /No profiles for 'com.example.app'/)
      expect(calls.size).to eq(1)
    end
  end

  it "writes App Store export options for automatic signing" do
    plist = described_class.options_plist("ABCDE12345")

    expect(plist).to include("<string>app-store-connect</string>", "<string>ABCDE12345</string>",
                             "<string>automatic</string>")
  end

  describe "the TestFlight action" do
    let(:config_path) { File.expand_path("../../../examples/flutter/release.yml", __dir__) }
    let(:env) { { "ASC_KEY_ID" => "KEY1", "ASC_ISSUER_ID" => "ISS", "ASC_KEY_CONTENT" => "pem" } }

    it "waits for processing and distributes to the configured groups" do
      received = nil
      allow(Fastlane::Actions::UploadToTestflightAction).to receive(:run) { |params| received = params }

      Dir.mktmpdir do |dir|
        ipa = File.join(dir, "App.ipa")
        File.write(ipa, "")
        Fastlane::Actions::MobileReleaseTestflightAction.run(
          { app: "example", ipa: ipa, changelog: "Fixes", processing_timeout: 3600, config_path: config_path },
          env: env
        )

        expect(received).to be_a(FastlaneCore::Configuration)
        expect(received.values(ask: false)).to include(
          app_identifier: "com.example.app", ipa: ipa, changelog: "Fixes",
          skip_waiting_for_build_processing: false, distribute_external: true, groups: ["Internal"]
        )
      end
    end

    it "only uploads when no group is configured" do
      options = Fastlane::Actions::MobileReleaseTestflightAction.upload_options(
        { ipa: "App.ipa", processing_timeout: 60 },
        Fastlane::MobileRelease::Config::IosApp.new(bundle_id: "com.example.app", team_id: "T", scheme: nil,
                                                    configuration: nil, project: "ios"),
        [], key
      )

      expect(options).to include(skip_submission: true)
      expect(options).not_to include(:groups)
    end
  end
end
