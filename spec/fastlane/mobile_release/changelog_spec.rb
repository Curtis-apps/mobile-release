# frozen_string_literal: true

require "json"

RSpec.describe Fastlane::MobileRelease::Changelog do
  # Pull requests as GitHub returns them: a feature landed as a two-layer stack under one story,
  # a fix with no issue, a chore, and a feature labelled out of the notes.
  let(:prs) do
    [{ number: 30, title: "feat(config): release.yml loader", labels: [],
       closes: [{ number: 6, title: "REL-1 · config: loader" }] },
     { number: 31, title: "feat(versioning): build numbers", labels: [],
       closes: [{ number: 7, title: "REL-1 · versioning" }] },
     { number: 35, title: "fix: crash when the listing is empty", labels: [], closes: [] },
     { number: 36, title: "chore: bump fastlane", labels: [], closes: [] },
     { number: 37, title: "feat: internal debug menu", labels: ["no-release-notes"], closes: [] }]
  end
  let(:source) do
    instance_double(Fastlane::MobileRelease::GitHubSource,
                    last_tag: "example-v1.3.0", merged_prs: prs,
                    parent: { number: 5, title: "REL-1 · Release core: config and build numbers" })
  end
  let(:changelog) { described_class.new(app: "example", exclude_types: %w[chore ci], source: source) }

  it "groups a stack under its story and keeps the other pull requests on their own" do
    expect(changelog.entries.map(&:to_h)).to eq(
      [{ type: "feat", title: "Release core: config and build numbers", prs: [30, 31] },
       { type: "fix", title: "Crash when the listing is empty", prs: [35] }]
    )
  end

  it "asks for pull requests since the app's last tag" do
    changelog

    expect(source).to have_received(:last_tag).with("example-v")
    expect(source).to have_received(:merged_prs).with(since: "example-v1.3.0")
  end

  it "writes tester notes grouped by type, with numbers" do
    expect(changelog.tester_notes(build_number: 2052, revision: "main@1a2b3c4")).to eq(<<~NOTES.chomp)
      Build 2052 · main@1a2b3c4

      New
      - Release core: config and build numbers (#30, #31)

      Fixed
      - Crash when the listing is empty (#35)
    NOTES
  end

  it "says when nothing changed" do
    allow(source).to receive(:merged_prs).and_return([])

    expect(changelog.tester_notes(build_number: 1, revision: "main@0")).to end_with("No changes since example-v1.3.0.")
  end

  it "keeps only what users notice for the stores" do
    allow(source).to receive(:merged_prs).and_return(
      prs + [{ number: 40, title: "refactor: split the adapter", labels: [], closes: [] }]
    )

    expect(changelog.user_visible.map(&:type)).to eq(%w[feat fix])
  end

  describe Fastlane::MobileRelease::GitHubSource do
    let(:result) { Fastlane::MobileRelease::Shell::Result }

    def source_answering(answers)
      runner = lambda do |command|
        key = answers.keys.find { |k| command.join(" ").include?(k) }
        key ? result.new(status: 0, output: answers[key]) : result.new(status: 1, output: "")
      end
      described_class.new(shell: Fastlane::MobileRelease::Shell.new(runner: runner))
    end

    it "keeps pull requests contained in HEAD and not in the last tag" do
      listed = [{ "number" => 31, "title" => "feat: b", "labels" => [],
                  "closingIssuesReferences" => [{ "number" => 7 }], "headRefOid" => "bbb", "mergeCommit" => nil },
                { "number" => 30, "title" => "feat: a", "labels" => [{ "name" => "x" }],
                  "closingIssuesReferences" => [], "headRefOid" => "aaa", "mergeCommit" => { "oid" => "m30" } },
                { "number" => 29, "title" => "feat: old", "labels" => [], "closingIssuesReferences" => [],
                  "headRefOid" => "old", "mergeCommit" => nil },
                { "number" => 28, "title" => "feat: open stack", "labels" => [], "closingIssuesReferences" => [],
                  "headRefOid" => "elsewhere", "mergeCommit" => nil }]
      source = source_answering(
        "git log -1 --format=%cI" => "2026-12-01T10:00:00Z\n", "gh pr list" => listed.to_json,
        "--is-ancestor bbb HEAD" => "", "--is-ancestor m30 HEAD" => "", "--is-ancestor old HEAD" => "",
        "--is-ancestor old example-v1.0.0" => "", "gh issue view 7" => "REL-1 · versioning\n"
      )

      expect(source.merged_prs(since: "example-v1.0.0")).to eq(
        [{ number: 30, title: "feat: a", labels: ["x"], closes: [] },
         { number: 31, title: "feat: b", labels: [], closes: [{ number: 7, title: "REL-1 · versioning" }] }]
      )
    end

    it "finds the newest tag of the app" do
      source = source_answering("git tag --list example-v*" => "example-v1.4.0\nexample-v1.3.0\n")

      expect(source.last_tag("example-v")).to eq("example-v1.4.0")
    end
  end
end
