# frozen_string_literal: true

require "stringio"
require "tmpdir"
require "fastlane/plugin/mobile_release/cli"

RSpec.describe Fastlane::MobileRelease::CLI do
  let(:flutter) { File.expand_path("../../../examples/flutter/release.yml", __dir__) }
  let(:calls) { [] }
  let(:out) { StringIO.new }
  let(:no_keychain) do
    Fastlane::MobileRelease::Shell.new(runner: lambda { |_|
      Fastlane::MobileRelease::Shell::Result.new(status: 1, output: "")
    })
  end
  let(:runner) do
    lambda_runner = Object.new
    log = calls
    lambda_runner.define_singleton_method(:call) do |name, **options|
      log << [name, options]
      { "build_number" => 2052, "build" => "/out/#{options[:platform]}.#{options[:format]}",
        "export_ios" => "/out/App.ipa" }[name]
    end
    lambda_runner
  end

  def cli(*args, env: {})
    described_class.start([*args, "--config", flutter], out: out, env: env, runner: runner, shell: no_keychain)
  end

  it "ships iOS to TestFlight: one build number, archive, App Store export, upload with notes" do
    cli("ship", "--platform", "ios", "--app", "example", "--env", "production", "--notes", "Fixes")

    expect(calls.map(&:first)).to eq(%w[build_number build export_ios testflight])
    expect(calls[1][1]).to include(platform: "ios", build_number: 2052)
    expect(calls[2][1]).to include(archive_path: "/out/ios.aab", destination: "testflight")
    expect(calls[3][1]).to include(ipa: "/out/App.ipa", changelog: "Fixes")
  end

  it "runs the signing script for install and cleanup, and refuses anything else" do
    commands = []
    shell = Fastlane::MobileRelease::Shell.new(runner: lambda { |command|
      commands << command
      Fastlane::MobileRelease::Shell::Result.new(status: command.first == "security" ? 1 : 0, output: "done")
    })
    described_class.start(%w[signing install], out: out, env: {}, runner: runner, shell: shell)
    described_class.start(%w[signing cleanup], out: out, env: {}, runner: runner, shell: shell)

    scripts = commands.select { |c| c.first == "bash" }
    expect(scripts.map(&:last)).to eq(%w[install cleanup])
    expect(scripts.first[1]).to end_with("mobile_release/scripts/ios_signing.sh")
    expect { described_class.start(%w[signing nope], out: out, env: {}, runner: runner, shell: shell) }
      .to raise_error(OptionParser::InvalidArgument)
  end

  it "ships Android to Play with the notes in every locale" do
    cli("ship", "--platform", "android", "--app", "example", "--env", "production", "--build-number", "3000",
        "--notes", "Fixes")

    expect(calls.map(&:first)).to eq(%w[build play])
    expect(calls[0][1]).to include(format: "aab", build_number: 3000)
    expect(calls[1][1][:release_notes]).to eq("en-US" => "Fixes", "es-ES" => "Fixes")
  end

  it "ships staging builds to Firebase: ad hoc IPA and APK, with the platform's app id" do
    cli("ship", "--platform", "all", "--app", "example", "--env", "staging", "--notes", "Build 2052",
        env: { "FIREBASE_APP_ID_IOS" => "1:1:ios:a", "FIREBASE_APP_ID_ANDROID" => "1:1:android:b" })

    expect(calls.map(&:first)).to eq(%w[build_number build export_ios firebase build firebase])
    expect(calls[2][1]).to include(destination: "firebase")
    expect(calls[3][1]).to include(file: "/out/App.ipa", app_id: "1:1:ios:a", notes: "Build 2052")
    expect(calls[5][1]).to include(file: "/out/android.apk", app_id: "1:1:android:b")
  end

  it "skips a platform the environment does not ship" do
    cli("ship", "--platform", "ios", "--app", "example", "--env", "screenshots")

    expect(calls.map(&:first)).to eq(%w[build_number])
    expect(out.string).to include("has no ios destination")
  end

  it "lets the Firebase action find the app's id when no variable gives one" do
    cli("ship", "--platform", "android", "--app", "example", "--env", "staging", "--notes", "n")

    expect(calls.last).to eq(["firebase", { environment: "staging", app: "example", file: "/out/android.apk",
                                            app_id: nil, notes: "n", config_path: flutter }])
  end

  it "names missing options" do
    expect { cli("ship", "--app", "example") }.to raise_error(OptionParser::MissingArgument, /--platform, --env/)
  end

  it "prints the build number for CI" do
    cli("build-number", "--app", "example", "--env", "production")

    expect(out.string).to eq("2052\n")
  end

  it "promotes Android with the rollout" do
    cli("promote", "--platform", "android", "--app", "example", "--from", "beta", "--rollout", "0.1")

    expect(calls).to eq([["promote", { platform: "android", app: "example", from: "beta", rollout: 0.1, version: nil,
                                       build_number: nil, config_path: flutter }]])
  end

  it "fills credentials from the macOS keychain when the environment lacks them" do
    keychain = Fastlane::MobileRelease::Shell.new(runner: lambda do |command|
      Fastlane::MobileRelease::Shell::Result.new(status: 0, output: "#{command[5]}-from-keychain\n")
    end)

    env = Fastlane::MobileRelease::Secrets.with_keychain({ "ASC_KEY_ID" => "set" }, shell: keychain, platform: "darwin")

    expect(env).to include("ASC_KEY_ID" => "set", "ASC_ISSUER_ID" => "ASC_ISSUER_ID-from-keychain")
  end

  it "checks the store listing" do
    cli("listing", "check", "--app", "example")

    expect(out.string).to eq("store/example: OK for the App Store and Google Play\n")
  end

  it "rejects an unknown listing subcommand" do
    expect { cli("listing", "push", "--app", "example") }.to raise_error(OptionParser::InvalidArgument, /check or sync/)
  end

  it "syncs the listing on both platforms" do
    cli("listing", "sync", "--app", "example", "--platform", "all", "--version", "1.4.0")

    expect(calls).to eq([["listing", { platform: "ios", app: "example", version: "1.4.0", config_path: flutter }],
                         ["listing", { platform: "android", app: "example", version: "1.4.0", config_path: flutter }]])
  end

  it "falls back to the build number when no changelog can be read" do
    cli("ship", "--platform", "android", "--app", "example", "--env", "production", "--build-number", "9")

    expect(calls.last[1][:release_notes]).to eq("en-US" => "Build 9", "es-ES" => "Build 9")
  end

  it "runs a screenshots step for every platform of the app" do
    cli("screenshots", "compose", "--app", "example")

    expect(calls).to eq([["screenshots", { step: "compose", app: "example", platform: "all", version: nil,
                                           config_path: flutter }]])
  end

  describe "tag" do
    it "tags the version, pushes it and publishes a release with the notes" do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, "release.yml"), File.read(flutter))
        File.write(File.join(dir, "pubspec.yaml"), "version: 1.5.0+9\n")
        commands = []
        shell = Fastlane::MobileRelease::Shell.new(runner: lambda do |command|
          commands << command
          output = { "pr list" => "[]", "--abbrev-ref" => "main", "--short" => "abc1234" }
                   .find { |k, _| command.join(" ").include?(k) }&.last.to_s
          Fastlane::MobileRelease::Shell::Result.new(status: command.first == "security" ? 1 : 0, output: output)
        end)

        args = ["tag", "--app", "example", "--build-number", "2052", "--config", File.join(dir, "release.yml")]
        described_class.start(args, out: out, env: {}, runner: runner, shell: shell)

        tag, push, release = commands.last(3)
        expect(tag).to eq(["git", "tag", "-a", "example-v1.5.0", "-m", "example 1.5.0 (2052)"])
        expect(push).to eq(%w[git push origin example-v1.5.0])
        expect(release.first(5)).to eq(["gh", "release", "create", "example-v1.5.0", "--title"])
        expect(release.last).to start_with("Build 2052 · main@abc1234")
      end
    end
  end

  describe "prepare" do
    it "bumps the version and opens a release pull request" do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, "release.yml"), File.read(flutter))
        File.write(File.join(dir, "pubspec.yaml"), "name: example\nversion: 1.4.2+9\n")
        commands = []
        shell = Fastlane::MobileRelease::Shell.new(runner: lambda do |command|
          commands << command
          Fastlane::MobileRelease::Shell::Result.new(status: command.first == "security" ? 1 : 0, output: "")
        end)

        args = ["prepare", "--app", "example", "--bump", "minor", "--config", File.join(dir, "release.yml")]
        described_class.start(args, out: out, env: {}, runner: runner, shell: shell)

        expect(File.read(File.join(dir, "pubspec.yaml"))).to include("version: 1.5.0+9")
        expect(commands.reject { |c| c.first == "security" }.map { |c| c.first(3) })
          .to eq([%w[git switch -c], %w[git add -A], %w[git commit -am], %w[git push -u], %w[gh pr create]])
        expect(out.string).to include("release/example-1.5.0")
      end
    end
  end

  describe "the action runner" do
    it "runs a plugin action by name with the CLI's environment" do
      runner = described_class::ActionRunner.new({ "MOBILE_RELEASE_BUILD_NUMBER" => "77" })

      expect(runner.call("build_number", app: "example", environment: "production", config_path: flutter)).to eq(77)
    end
  end
end
