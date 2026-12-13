# frozen_string_literal: true

require "tmpdir"

RSpec.describe Fastlane::MobileRelease::StoreNotes do
  let(:entry) { Fastlane::MobileRelease::Changelog::Entry }
  let(:entries) do
    [entry.new(type: "feat", title: "Pair a controller in two steps", prs: [30, 31]),
     entry.new(type: "fix", title: "Alerts no longer repeat after a restart", prs: [35])]
  end

  # A stand-in for Anthropic::Client: records each request and answers with the next text.
  def fake_client(*answers, stop_reason: :end_turn)
    requests = []
    messages = Object.new
    messages.define_singleton_method(:create) do |**params|
      requests << params
      block = Struct.new(:type, :text).new(:text, answers.shift)
      Struct.new(:stop_reason, :content).new(stop_reason, [block])
    end
    client = Object.new
    client.define_singleton_method(:messages) { messages }
    [client, requests]
  end

  it "asks Claude once per locale, with the changes, the locale and the limit" do
    client, requests = fake_client("Pair your controller in two steps.", "Empareja tu controlador en dos pasos.")

    drafts = described_class.new(env: {}, client: client).draft(entries, %w[en-US es-ES])

    expect(drafts).to eq("en-US" => "Pair your controller in two steps.",
                         "es-ES" => "Empareja tu controlador en dos pasos.")
    expect(requests.first).to include(model: :"claude-opus-5-5", output_config: { effort: "medium" })
    expect(requests.last[:messages].first[:content]).to include("Locale: es-ES", "Character limit: 500",
                                                                "- Alerts no longer repeat after a restart")
  end

  it "asks again for a shorter text, then falls back to the plain list" do
    client, requests = fake_client("x" * 600, "y" * 520)

    drafts = described_class.new(env: {}, client: client).draft(entries, %w[en-US])

    expect(requests.size).to eq(2)
    expect(requests.last[:messages].first[:content]).to include("previous text had 600 characters")
    expect(drafts["en-US"]).to eq("• Pair a controller in two steps\n• Alerts no longer repeat after a restart")
  end

  it "uses the plain list when Claude declines" do
    client, = fake_client("", stop_reason: :refusal)

    expect(described_class.new(env: {}, client: client).draft(entries, %w[en-US])["en-US"])
      .to start_with("• Pair a controller")
  end

  it "uses the plain list without an API key, never calling Claude" do
    drafts = described_class.new(env: {}).draft(entries, %w[en-US es-ES])

    expect(drafts.values.uniq).to eq(["• Pair a controller in two steps\n• Alerts no longer repeat after a restart"])
  end

  it "drops the last entries until the plain list fits" do
    many = Array.new(40) { |i| entry.new(type: "feat", title: "Change number #{i} with a fairly long title", prs: [i]) }

    text = described_class.new(env: {}).plain(many)

    expect(text.length).to be <= 500
    expect(text).to start_with("• Change number 0")
  end

  it "writes one release_notes.txt per locale" do
    Dir.mktmpdir do |dir|
      described_class.new(env: {}).write({ "en-US" => "New things", "es-ES" => "Cosas nuevas" }, dir)

      expect(File.read(File.join(dir, "es-ES/release_notes.txt"))).to eq("Cosas nuevas\n")
    end
  end
end
