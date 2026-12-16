# frozen_string_literal: true

require "tmpdir"

RSpec.describe Fastlane::MobileRelease::Adapters::Flutter do
  let(:key) do
    Fastlane::MobileRelease::Credentials::AppStoreConnectKey.new(key_id: "KEY1", issuer_id: "ISS", content: "pem")
  end

  def config(flavor: nil, target: nil, configuration: nil)
    app = { "ios" => { "bundle_id" => "com.example.app", "team_id" => "ABCDE12345" },
            "android" => { "package" => "com.example.app" } }
    app["flavor"] = flavor if flavor
    app["ios"]["configuration"] = configuration if configuration
    production = { "ios" => "testflight", "android" => "play", "config" => "env/production.json" }
    production["target"] = target if target
    Fastlane::MobileRelease::Config.new(
      { "framework" => "flutter", "apps" => { "example" => app }, "environments" => { "production" => production } }
    )
  end

  def build(cfg, root, shell, &)
    adapter = described_class.new(cfg, shell: shell, root: root)
    yield adapter, cfg.app("example"), cfg.environment("production")
  end

  it "configures with flutter, then archives with the API key and automatic signing" do
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "ios/Runner.xcworkspace"))
      shell, calls = fake_shell(root)

      archive = build(config(target: "lib/main_production.dart"), root, shell) do |adapter, app, env|
        adapter.archive_ios(app: app, environment: env, build_number: 2052, key: key)
      end

      expect(calls[0]).to eq(["flutter", "build", "ios", "--config-only", "--release", "--build-number=2052",
                              "--target=lib/main_production.dart", "--dart-define-from-file=env/production.json"])
      expect(calls[1]).to include("-workspace", "#{root}/ios/Runner.xcworkspace", "-scheme", "Runner",
                                  "-configuration", "Release", "-allowProvisioningUpdates",
                                  "-authenticationKeyID", "KEY1", "CODE_SIGN_STYLE=Automatic",
                                  "DEVELOPMENT_TEAM=ABCDE12345", "CODE_SIGN_IDENTITY=Apple Development",
                                  "PROVISIONING_PROFILE_SPECIFIER=")
      expect(archive).to eq("#{root}/build/ios/archive/Runner.xcarchive")
    end
  end

  it "archives with the installed profile: project switched to manual, nothing overridden, no API key" do
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "ios/Runner.xcworkspace"))
      shell, calls = fake_shell(root)
      signing = instance_double(Fastlane::MobileRelease::ManualSigning, verify_archive!: nil)
      allow(signing).to receive(:apply)

      build(config(flavor: "brand", configuration: "Release-brandUat"), root, shell) do |adapter, app, env|
        adapter.archive_ios(app: app, environment: env, build_number: 7, key: nil, signing: signing)
      end

      expect(signing).to have_received(:apply).with(project: "#{root}/ios/Runner.xcodeproj",
                                                    configuration: "Release-brandUat", team_id: "ABCDE12345")
      expect(calls[1]).to include("-configuration", "Release-brandUat")
      expect(calls[1]).not_to include("-allowProvisioningUpdates", "CODE_SIGN_STYLE=Automatic")
      expect(calls[1].grep(/\A(CODE_SIGN|PROVISIONING|DEVELOPMENT_TEAM)/)).to be_empty
      expect(signing).to have_received(:verify_archive!).with("#{root}/build/ios/archive/brand.xcarchive")
    end
  end

  it "uses the environment's flavor for the scheme and configuration" do
    Dir.mktmpdir do |root|
      shell, calls = fake_shell(root)

      build(config(flavor: "brand{Env}"), root, shell) do |adapter, app, env|
        adapter.archive_ios(app: app, environment: env, build_number: 7, key: key)
      end

      expect(calls[0]).to include("--flavor=brandProduction")
      expect(calls[1]).to include("-project", "#{root}/ios/Runner.xcodeproj", "-scheme", "brandProduction",
                                  "-configuration", "Release-brandProduction")
    end
  end

  it "lets release.yml name the configuration" do
    Dir.mktmpdir do |root|
      shell, calls = fake_shell(root)

      build(config(flavor: "brand", configuration: "Release-brandProd"), root, shell) do |adapter, app, env|
        adapter.archive_ios(app: app, environment: env, build_number: 7, key: key)
      end

      expect(calls[1]).to include("-configuration", "Release-brandProd")
    end
  end

  it "retries the archive when Apple's provisioning API times out, then reports a real error" do
    Dir.mktmpdir do |root|
      shell, calls = fake_shell(root, fail_with: "error: The request timed out.")

      expect do
        build(config, root, shell) do |adapter, app, env|
          adapter.archive_ios(app: app, environment: env, build_number: 7, key: key)
        end
      end.to raise_error(Fastlane::MobileRelease::BuildError,
                         /xcodebuild archive .* failed:\nerror: The request timed out/)
      expect(calls.count { |c| c.first == "xcodebuild" }).to eq(3)
    end
  end

  it "builds an app bundle and finds it" do
    Dir.mktmpdir do |root|
      shell, calls = fake_shell(root, artifacts: { "appbundle" => "build/app/outputs/bundle/release/app-release.aab" })

      aab = build(config, root, shell) do |adapter, app, env|
        adapter.build_android(app: app, environment: env, build_number: 2052, format: :aab)
      end

      expect(calls[0]).to eq(["flutter", "build", "appbundle", "--release", "--build-number=2052",
                              "--dart-define-from-file=env/production.json"])
      expect(aab).to eq("#{root}/build/app/outputs/bundle/release/app-release.aab")
    end
  end

  it "builds a debug APK with the pubspec build number, not a fixed one" do
    Dir.mktmpdir do |root|
      shell, calls = fake_shell(
        root, artifacts: { "apk" => "build/app/outputs/flutter-apk/app-brandproduction-debug.apk" }
      )

      build(config(flavor: "brand{Env}"), root, shell) do |adapter, app, env|
        adapter.debug_build(platform: "android", app: app, environment: env)
      end

      expect(calls[0]).to eq(["flutter", "build", "apk", "--debug", "--flavor=brandProduction",
                              "--dart-define-from-file=env/production.json"])
    end
  end

  it "builds a flavored APK and finds it" do
    Dir.mktmpdir do |root|
      shell, = fake_shell(root, artifacts: { "apk" => "build/app/outputs/flutter-apk/app-brandproduction-release.apk" })

      apk = build(config(flavor: "brand{Env}"), root, shell) do |adapter, app, env|
        adapter.build_android(app: app, environment: env, build_number: 2052, format: :apk)
      end

      expect(apk).to end_with("flutter-apk/app-brandproduction-release.apk")
    end
  end

  it "says what it expected when the build leaves no artifact" do
    Dir.mktmpdir do |root|
      shell, = fake_shell(root)

      expect do
        build(config, root, shell) do |adapter, app, env|
          adapter.build_android(app: app, environment: env, build_number: 1, format: :aab)
        end
      end.to raise_error(Fastlane::MobileRelease::BuildError,
                         %r{no app bundle matches build/app/outputs/bundle/release/\*\.aab})
    end
  end

  describe "the fastlane action" do
    let(:config_path) { File.expand_path("../../../../examples/flutter/release.yml", __dir__) }

    it "runs the before_build hook first" do
      adapter = instance_double(described_class, build_android: "/tmp/app.aab")
      hooks = instance_double(Fastlane::MobileRelease::Hooks, before_build: nil)

      Fastlane::Actions::MobileReleaseBuildAction.run(
        { platform: "android", app: "example", environment: "production", format: "aab", build_number: 7,
          config_path: config_path }, adapter: adapter, hooks: hooks
      )

      expect(hooks).to have_received(:before_build).with(hash_including(platform: "android"))
    end

    it "uses the computed build number and records the artifact" do
      adapter = instance_double(described_class, build_android: "/tmp/app.aab")
      Fastlane::Actions.lane_context[Fastlane::Actions::SharedValues::MOBILE_RELEASE_BUILD_NUMBER] = 2052

      Fastlane::Actions::MobileReleaseBuildAction.run(
        { platform: "android", app: "example", environment: "production", format: "aab", build_number: nil,
          config_path: config_path }, adapter: adapter
      )

      expect(adapter).to have_received(:build_android).with(hash_including(build_number: 2052, format: :aab))
      expect(Fastlane::Actions.lane_context[Fastlane::Actions::SharedValues::MOBILE_RELEASE_ANDROID_ARTIFACT_PATH])
        .to eq("/tmp/app.aab")
    end

    it "needs a build number" do
      Fastlane::Actions.lane_context.delete(Fastlane::Actions::SharedValues::MOBILE_RELEASE_BUILD_NUMBER)

      expect do
        Fastlane::Actions::MobileReleaseBuildAction.run(
          { platform: "android", app: "example", environment: "production", format: "aab", build_number: nil,
            config_path: config_path }, adapter: instance_double(described_class)
        )
      end.to raise_error(FastlaneCore::Interface::FastlaneError, /No build number/)
    end
  end
end
