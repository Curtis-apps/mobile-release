# frozen_string_literal: true

RSpec.describe Fastlane::MobileRelease do
  it "has a semantic version" do
    expect(Fastlane::MobileRelease::VERSION).to match(/\A\d+\.\d+\.\d+\z/)
  end

  it "loads every action and helper file it ships" do
    expect(described_class.all_classes).to all(end_with(".rb"))
  end
end
