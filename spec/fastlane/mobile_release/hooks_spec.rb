# frozen_string_literal: true

RSpec.describe Fastlane::MobileRelease::Hooks do
  let(:base) do
    { "framework" => "flutter", "hooks" => { "before_build" => "scripts/before-build.sh" },
      "apps" => { "brand" => { "flavor" => "brand{Env}",
                               "ios" => { "bundle_id" => "com.example.brand", "team_id" => "T" } } },
      "environments" => { "uat" => { "ios" => "firebase" } } }
  end
  let(:config) { Fastlane::MobileRelease::Config.new(base, path: "/repo/release.yml") }

  it "runs the command in the app's directory with the build's app, environment, platform and flavor" do
    runs = []
    described_class.new(config, runner: ->(env, command, dir) { runs << [env, command, dir] })
                   .before_build(app: config.app("brand"), environment: config.environment("uat"), platform: "ios")

    expect(runs).to eq([[{ "APP" => "brand", "ENVIRONMENT" => "uat", "PLATFORM" => "ios", "FLAVOR" => "brandUat" },
                         "scripts/before-build.sh", "/repo"]])
  end

  it "stops the build when the command fails" do
    expect do
      described_class.new(config, runner: ->(*) { false })
                     .before_build(app: config.app("brand"), environment: config.environment("uat"), platform: "ios")
    end.to raise_error(Fastlane::MobileRelease::BuildError, "hooks.before_build failed: scripts/before-build.sh")
  end

  it "does nothing without a hook" do
    plain = Fastlane::MobileRelease::Config.new(base.except("hooks"))
    runner = ->(*) { raise "must not run" }

    expect do
      described_class.new(plain, runner: runner)
                     .before_build(app: plain.app("brand"), environment: plain.environment("uat"), platform: "ios")
    end.not_to raise_error
  end

  it "runs a real shell command with the variables set" do
    out = File.join(Dir.mktmpdir, "out.txt")
    real = Fastlane::MobileRelease::Config.new(base.merge("hooks" => { "before_build" => "echo $APP-$FLAVOR > #{out}" }),
                                               path: "/tmp/release.yml")
    described_class.new(real).before_build(app: real.app("brand"), environment: real.environment("uat"),
                                           platform: "ios")

    expect(File.read(out)).to eq("brand-brandUat\n")
  end
end
