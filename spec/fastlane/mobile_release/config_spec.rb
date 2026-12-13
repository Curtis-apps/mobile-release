# frozen_string_literal: true

require "tmpdir"

RSpec.describe Fastlane::MobileRelease::Config do
  let(:examples) { File.expand_path("../../../examples", __dir__) }
  let(:minimal) do
    {
      "framework" => "flutter",
      "apps" => { "example" => { "ios" => { "bundle_id" => "com.example.app", "team_id" => "ABCDE12345" } } },
      "environments" => { "production" => { "ios" => "testflight" } }
    }
  end

  def config(data) = described_class.new(data)

  def error_for(data)
    config(data)
    raise "expected a ConfigError"
  rescue Fastlane::MobileRelease::ConfigError => e
    e.message
  end

  def with(path, value, base = minimal)
    data = Marshal.load(Marshal.dump(base))
    *parents, last = path
    target = parents.reduce(data) { |node, key| node[key] ||= {} }
    value.nil? ? target.delete(last) : target[last] = value
    data
  end

  describe "the examples" do
    it "loads the Flutter example with its defaults" do
      flutter = described_class.load(File.join(examples, "flutter/release.yml"))

      expect(flutter.framework).to eq("flutter")
      expect(flutter.app("example").ios.scheme).to be_nil
      expect(flutter.app("example").ios.project).to eq("ios")
      expect(flutter.app("example").android.module_name).to eq("app")
      expect(flutter.environment("staging").firebase_groups).to eq(["testers"])
      expect(flutter.environment("screenshots").ios).to eq("none")
      expect(flutter.screenshots.driver).to eq("maestro")
    end

    it "loads the Compose Multiplatform example with its defaults" do
      cmp = described_class.load(File.join(examples, "cmp/release.yml"))

      expect(cmp.version).to eq("1.2.0")
      expect(cmp.apps.keys).to eq(%w[north south])
      expect(cmp.app("south").ios.project).to eq("iosApp")
      expect(cmp.app("south").android.module_name).to eq("androidApp")
      expect(cmp.play_track).to eq("beta")
      expect(cmp.play_rollout).to eq(0.2)
    end
  end

  describe "defaults" do
    it "fills store and notes settings left out" do
      result = config(minimal)

      expect(result.play_track).to eq("internal")
      expect(result.play_rollout).to be_nil
      expect(result.testflight_groups).to eq([])
      expect(result.locales).to eq(["en-US"])
      expect(result.notes_exclude_types).to include("chore", "ci")
      expect(result.screenshots).to be_nil
    end
  end

  describe "errors name the field" do
    it "requires the framework" do
      expect(error_for(with(["framework"], nil))).to eq(
        "release.yml: framework is required (one of: flutter, cmp)"
      )
    end

    it "rejects an unknown framework" do
      expect(error_for(with(["framework"], "react-native"))).to include("framework must be one of: flutter, cmp")
    end

    it "rejects unknown fields with the allowed ones" do
      expect(error_for(with(%w[apps example ios bundle], "x"))).to eq(
        "release.yml: apps.example.ios.bundle is not a known field " \
        "(allowed: bundle_id, team_id, scheme, configuration, project)"
      )
    end

    it "requires a bundle id" do
      expect(error_for(with(%w[apps example ios bundle_id], nil))).to eq(
        "release.yml: apps.example.ios.bundle_id is required"
      )
    end

    it "requires a version for Compose Multiplatform" do
      expect(error_for(with(["framework"], "cmp"))).to include("version is required for Compose Multiplatform")
    end

    it "rejects a version that is not x.y.z" do
      expect(error_for(with(["version"], "1.2"))).to include("version must look like 1.2.3")
    end

    it "rejects a destination with no matching app section" do
      expect(error_for(with(%w[environments production android], "play"))).to eq(
        "release.yml: environments.production.android is play but no app has an android section"
      )
    end

    it "rejects an unknown Play track" do
      expect(error_for(with(%w[play track], "nightly"))).to include("play.track must be one of")
    end

    it "rejects a rollout outside (0, 1]" do
      expect(error_for(with(%w[play rollout], 1.5))).to include("play.rollout must be a number between 0 and 1")
    end

    it "rejects locales that are not a list of strings" do
      expect(error_for(with(["locales"], "en-US"))).to eq("release.yml: locales must be a list of strings")
    end

    it "rejects screenshots pointing at a missing environment" do
      expect(error_for(with(["screenshots"], { "environment" => "demo" }))).to eq(
        "release.yml: screenshots.environment names no environment in environments"
      )
    end

    it "takes an accent per app and checks it" do
      expect(config(with(%w[apps example accent], "#2E7D32")).app("example").accent).to eq("#2E7D32")
      expect(error_for(with(%w[apps example accent], "green"))).to eq(
        "release.yml: apps.example.accent must be a colour like #0064F7"
      )
    end

    it "rejects an accent that is not a hex colour" do
      data = with(["screenshots"], { "environment" => "production", "accent" => "blue" })

      expect(error_for(data)).to eq("release.yml: screenshots.accent must be a colour like #0064F7")
    end

    it "rejects the entrypoint driver outside Flutter" do
      data = with(["framework"], "cmp")
      data["version"] = "1.0.0"
      data["screenshots"] = { "environment" => "production", "driver" => "entrypoint" }

      expect(error_for(data)).to include("screenshots.driver entrypoint works only with Flutter")
    end

    it "requires an app to have a platform" do
      expect(error_for(with(%w[apps example], {}))).to eq("release.yml: apps.example needs ios, android or both")
    end

    it "names missing apps and environments on lookup" do
      result = config(minimal)

      expect { result.app("other") }.to raise_error(Fastlane::MobileRelease::ConfigError, /no app 'other'/)
      expect { result.environment("qa") }.to raise_error(Fastlane::MobileRelease::ConfigError, /no environment 'qa'/)
    end
  end

  describe "flavors and targets" do
    it "puts the environment's name into the flavor" do
      app = config(with(%w[apps example flavor], "brand{Env}")).app("example")

      expect([app.flavor_for("production"), app.flavor_for("uat")]).to eq(%w[brandProduction brandUat])
    end

    it "keeps a plain flavor and no flavor as they are" do
      expect(config(with(%w[apps example flavor], "brand")).app("example").flavor_for("uat")).to eq("brand")
      expect(config(minimal).app("example").flavor_for("uat")).to be_nil
    end

    it "takes a Flutter entry point per environment" do
      data = with(%w[environments production target], "lib/main_production.dart")

      expect(config(data).environment("production").target).to eq("lib/main_production.dart")
    end

    it "rejects an entry point for Compose Multiplatform" do
      data = with(%w[environments production target], "lib/main.dart")
      data["framework"] = "cmp"
      data["version"] = "1.0.0"

      expect(error_for(data)).to include("environments.production.target is a Flutter entry point")
    end
  end

  describe "per-app and per-environment values" do
    let(:two_apps) do
      data = with(%w[apps other], { "ios" => { "bundle_id" => "com.example.other", "team_id" => "T" },
                                    "android" => { "package" => "com.example.other" } })
      data["environments"] = {
        "uat" => { "ios" => "firebase", "config" => "env/{app}/{env}/env.{app}{Env}.json", "id_suffix" => ".uat",
                   "firebase" => { "groups" => ["qa"], "app_ids" => { "other" => { "ios" => "1:1:ios:a" } } } },
        "prod" => { "ios" => "testflight", "config" => "env/{app}/prod.json" }
      }
      config(data)
    end

    it "fills {app}, {env} and {Env} in an environment's config for one app" do
      expect(two_apps.environment_for("uat", "other").config).to eq("env/other/uat/env.otherUat.json")
      expect(two_apps.environment_for("prod", "example").config).to eq("env/example/prod.json")
    end

    it "appends the environment's id suffix to the app's ids, and only there" do
      expect(two_apps.app_in("other", "uat").ios.bundle_id).to eq("com.example.other.uat")
      expect(two_apps.app_in("other", "uat").android.package).to eq("com.example.other.uat")
      expect(two_apps.app_in("other", "prod").ios.bundle_id).to eq("com.example.other")
    end

    it "keeps Firebase app ids per app and platform" do
      expect(two_apps.environment("uat").firebase_app_ids).to eq("other" => { "ios" => "1:1:ios:a" })
    end

    it "rejects Firebase ids for an unknown app and a suffix without a dot" do
      bad_ids = with(%w[environments production firebase], { "app_ids" => { "ghost" => { "ios" => "x" } } })
      bad_suffix = with(%w[environments production id_suffix], "uat")

      expect(error_for(bad_ids))
        .to eq("release.yml: environments.production.firebase.app_ids.ghost names no app in apps")
      expect(error_for(bad_suffix)).to include("environments.production.id_suffix must start with a dot")
    end
  end

  describe ".load" do
    it "reports a missing file" do
      expect { described_class.load("/nonexistent/release.yml") }
        .to raise_error(Fastlane::MobileRelease::ConfigError, "/nonexistent/release.yml: file not found")
    end

    it "reports invalid YAML with the line" do
      Dir.mktmpdir do |dir|
        path = File.join(dir, "release.yml")
        File.write(path, "framework: flutter\napps: [\n")

        expect { described_class.load(path) }
          .to raise_error(Fastlane::MobileRelease::ConfigError, /invalid YAML .* line/)
      end
    end
  end

  describe "the fastlane action" do
    it "turns a config error into a user error" do
      expect { Fastlane::Actions::MobileReleaseConfigAction.run(path: "/nonexistent/release.yml") }
        .to raise_error(FastlaneCore::Interface::FastlaneError, /file not found/)
    end
  end
end
