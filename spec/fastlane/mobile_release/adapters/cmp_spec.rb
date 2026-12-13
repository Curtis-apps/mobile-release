# frozen_string_literal: true

require "tmpdir"

RSpec.describe Fastlane::MobileRelease::Adapters::Cmp do
  let(:key) do
    Fastlane::MobileRelease::Credentials::AppStoreConnectKey.new(key_id: "KEY1", issuer_id: "ISS", content: "pem")
  end
  let(:cfg) { Fastlane::MobileRelease::Config.load(File.expand_path("../../../../examples/cmp/release.yml", __dir__)) }

  def in_project(root)
    FileUtils.mkdir_p(File.join(root, "config"))
    File.write(File.join(root, "config/production.properties"), "# API\nAPI_URL=https://api.example.com\n\nFLAG=on\n")
    File.write(File.join(root, "gradlew"), "")
    FileUtils.mkdir_p(File.join(root, "iosApp/iosApp.xcodeproj"))
  end

  def adapter(root, shell) = described_class.new(cfg, shell: shell, root: root)

  it "archives with the version, build number and config as build settings" do
    Dir.mktmpdir do |root|
      in_project(root)
      shell, calls = fake_shell(root)

      archive = adapter(root, shell).archive_ios(app: cfg.app("north"), environment: cfg.environment("production"),
                                                 build_number: 2052, key: key)

      expect(calls.first).to include("-project", "#{root}/iosApp/iosApp.xcodeproj", "-scheme", "iosApp",
                                     "-configuration", "Release", "CURRENT_PROJECT_VERSION=2052",
                                     "MARKETING_VERSION=1.2.0", "API_URL=https://api.example.com", "FLAG=on",
                                     "CODE_SIGN_STYLE=Automatic", "-authenticationKeyID", "KEY1")
      expect(archive).to eq("#{root}/build/ios/archive/iosApp.xcarchive")
    end
  end

  it "generates the Xcode project first when there is a project.yml" do
    Dir.mktmpdir do |root|
      in_project(root)
      File.write(File.join(root, "iosApp/project.yml"), "name: iosApp\n")
      shell, calls = fake_shell(root)

      adapter(root, shell).archive_ios(app: cfg.app("north"), environment: cfg.environment("production"),
                                       build_number: 1, key: key)

      expect(calls.first).to eq(["xcodegen", "generate", "--spec", "#{root}/iosApp/project.yml"])
      expect(calls[1][0..1]).to eq(%w[xcodebuild archive])
    end
  end

  it "builds the flavor's bundle with Gradle and finds it" do
    Dir.mktmpdir do |root|
      in_project(root)
      aab_path = "androidApp/build/outputs/bundle/northRelease/androidApp-north-release.aab"
      shell, calls = fake_shell(root, artifacts: { "bundleNorthRelease" => aab_path })

      aab = adapter(root, shell).build_android(app: cfg.app("north"), environment: cfg.environment("production"),
                                               build_number: 2052, format: :aab)

      expect(calls.first).to eq(["#{root}/gradlew", ":androidApp:bundleNorthRelease", "-PversionCode=2052",
                                 "-PversionName=1.2.0", "-PAPI_URL=https://api.example.com", "-PFLAG=on"])
      expect(aab).to end_with("bundle/northRelease/androidApp-north-release.aab")
    end
  end

  it "builds a flavor's APK" do
    Dir.mktmpdir do |root|
      in_project(root)
      apk_path = "androidApp/build/outputs/apk/south/release/androidApp-south-release.apk"
      shell, calls = fake_shell(root, artifacts: { "assembleSouthRelease" => apk_path })

      apk = adapter(root, shell).build_android(app: cfg.app("south"), environment: cfg.environment("production"),
                                               build_number: 3, format: :apk)

      expect(calls.first[1]).to eq(":androidApp:assembleSouthRelease")
      expect(apk).to end_with("apk/south/release/androidApp-south-release.apk")
    end
  end

  it "builds a module given as a folder as its Gradle project path" do
    Dir.mktmpdir do |root|
      in_project(root)
      data = YAML.safe_load_file(cfg.path)
      data["apps"]["north"]["android"]["module"] = "apps/android"
      nested = Fastlane::MobileRelease::Config.new(data)
      shell, calls = fake_shell(root, artifacts: {
                                  "bundleNorthRelease" => "apps/android/build/outputs/bundle/northRelease/app.aab"
                                })

      aab = described_class.new(nested, shell: shell, root: root)
                           .build_android(app: nested.app("north"), environment: nested.environment("production"),
                                          build_number: 1, format: :aab)

      expect(calls.first[1]).to eq(":apps:android:bundleNorthRelease")
      expect(aab).to end_with("apps/android/build/outputs/bundle/northRelease/app.aab")
    end
  end

  it "needs the Gradle wrapper" do
    Dir.mktmpdir do |root|
      shell, = fake_shell(root)

      expect do
        adapter(root, shell).build_android(app: cfg.app("north"), environment: cfg.environment("production"),
                                           build_number: 1, format: :aab)
      end.to raise_error(Fastlane::MobileRelease::BuildError, /no Gradle wrapper/)
    end
  end

  it "rejects a config line that is not key=value" do
    Dir.mktmpdir do |root|
      in_project(root)
      File.write(File.join(root, "config/production.properties"), "API_URL\n")
      shell, = fake_shell(root)

      expect do
        adapter(root, shell).build_android(app: cfg.app("north"), environment: cfg.environment("production"),
                                           build_number: 1, format: :aab)
      end.to raise_error(Fastlane::MobileRelease::BuildError, /'API_URL' is not key=value/)
    end
  end

  it "is the adapter for framework cmp" do
    expect(Fastlane::MobileRelease::Adapters.for(cfg)).to be_a(described_class)
  end
end
