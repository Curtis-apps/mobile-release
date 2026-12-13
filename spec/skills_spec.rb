# frozen_string_literal: true

require "yaml"

RSpec.describe "skills/store-assets" do
  let(:text) { File.read(File.expand_path("../skills/store-assets/SKILL.md", __dir__)) }

  it "has the front matter agents need to find it" do
    front = YAML.safe_load(text[/\A---\n(.*?)\n---/m, 1])

    expect(front["name"]).to eq("store-assets")
    expect(front["description"]).to include("screenshots")
  end

  it "keeps the MIT notice of the guidance it adapts" do
    expect(text).to include("app-launch-skill", "MIT License", "Copyright (c) 2026 Parth Jadhav")
  end

  it "only names commands the CLI has" do
    usage = Fastlane::MobileRelease::CLI::USAGE
    text.scan(/mobile-release (screenshots \w+|prepare)/).flatten.uniq.each do |command|
      expect(usage).to include(command.split.first)
    end
  end
end
