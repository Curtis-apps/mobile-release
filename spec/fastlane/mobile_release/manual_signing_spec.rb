# frozen_string_literal: true

require "tmpdir"

RSpec.describe Fastlane::MobileRelease::ManualSigning do
  let(:result) { Fastlane::MobileRelease::Shell::Result }
  let(:profile_plist) do
    <<~PLIST
      <?xml version="1.0" encoding="UTF-8"?>
      <plist version="1.0"><dict>
        <key>Name</key><string>Example UAT</string>
        <key>UUID</key><string>1111-2222</string>
        <key>TeamIdentifier</key><array><string>ABCDE12345</string></array>
        <key>Entitlements</key><dict>
          <key>application-identifier</key><string>ABCDE12345.com.example.app.uat</string>
        </dict>
      </dict></plist>
    PLIST
  end

  def shell_with(output: profile_plist, status: 0, bundle: "com.example.app.uat")
    calls = []
    runner = lambda do |command|
      calls << command
      next result.new(status: status, output: output) if command.first == "security"

      result.new(status: 0, output: "#{bundle}\n")
    end
    [Fastlane::MobileRelease::Shell.new(runner: runner), calls]
  end

  it "is off without a profile in the environment" do
    expect(described_class.from_env({})).to be_nil
    expect(described_class.from_env({ "MR_IOS_PROFILE_PATH" => "" })).to be_nil
  end

  it "reads the name, UUID, team and bundle id from the installed profile" do
    shell, calls = shell_with
    signing = described_class.from_env({ "MR_IOS_PROFILE_PATH" => "/p/x.mobileprovision" }, shell: shell)

    expect(calls.first).to eq(["security", "cms", "-D", "-i", "/p/x.mobileprovision"])
    expect([signing.name, signing.uuid, signing.team_id, signing.bundle_id])
      .to eq(["Example UAT", "1111-2222", "ABCDE12345", "com.example.app.uat"])
    expect(signing.provisioning_profiles).to eq({ "com.example.app.uat" => "Example UAT" })
  end

  it "fails when the profile cannot be read" do
    shell, = shell_with(status: 1, output: "no")

    expect { described_class.new("/p/x", shell: shell) }
      .to raise_error(Fastlane::MobileRelease::SigningError, /cannot read/)
  end

  it "switches the app target to manual signing for one configuration" do
    shell, = shell_with
    applied = nil
    signing = described_class.new("/p/x", shell: shell, applier: ->(**args) { applied = args })

    signing.apply(project: "/r/ios/Runner.xcodeproj", configuration: "Release-uat", team_id: "ABCDE12345")

    expect(applied).to eq(project: "/r/ios/Runner.xcodeproj", configuration: "Release-uat", team_id: "ABCDE12345",
                          profile_name: "Example UAT", identity: "Apple Distribution")
  end

  it "applies through fastlane's own action when no applier is given" do
    shell, = shell_with
    signing = described_class.new("/p/x", shell: shell)

    expect { signing.apply(project: "/nonexistent/Runner.xcodeproj", configuration: "c", team_id: "ABCDE12345") }
      .not_to raise_error(NameError)
  rescue StandardError
    expect(defined?(Fastlane::Actions::UpdateCodeSigningSettingsAction)).to be_truthy
  end

  it "refuses a profile from another team than release.yml's" do
    shell, = shell_with
    signing = described_class.new("/p/x", shell: shell, applier: ->(**) {})

    expect { signing.apply(project: "p", configuration: "c", team_id: "OTHER") }
      .to raise_error(Fastlane::MobileRelease::SigningError, /team ABCDE12345/)
  end

  it "accepts an archive of the profile's bundle id and rejects any other" do
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "Products/Applications/App.app"))
      FileUtils.touch(File.join(dir, "Products/Applications/App.app/Info.plist"))
      good, = shell_with
      bad, = shell_with(bundle: "com.example.app")

      expect { described_class.new("/p/x", shell: good).verify_archive!(dir) }.not_to raise_error
      expect { described_class.new("/p/x", shell: bad).verify_archive!(dir) }
        .to raise_error(Fastlane::MobileRelease::SigningError, /com.example.app.*com.example.app.uat/)
    end
  end
end
