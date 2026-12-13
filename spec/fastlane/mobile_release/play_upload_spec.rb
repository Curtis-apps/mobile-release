# frozen_string_literal: true

require "tmpdir"

RSpec.describe Fastlane::MobileRelease::PlayUpload do
  let(:result) { Fastlane::MobileRelease::Shell::Result }
  let(:release_cert) { "Signer #1:\nOwner: CN=Example Release, O=Example\n" }
  let(:uploads) { [] }

  def upload_with(keytool_output, status: 0, **options)
    shell = Fastlane::MobileRelease::Shell.new(runner: ->(_) { result.new(status: status, output: keytool_output) })
    seen_notes = {}
    uploader = lambda do |opts|
      Dir[File.join(opts[:metadata_path], "*/changelogs/default.txt")].each do |f|
        seen_notes[f.split("/")[-3]] = File.read(f)
      end
      uploads << opts.merge(seen_notes: seen_notes)
    end
    Dir.mktmpdir do |dir|
      aab = File.join(dir, "app-release.aab")
      File.write(aab, "bundle")
      described_class.new(shell: shell, uploader: uploader)
                     .upload(aab: aab, package: "com.example.app", track: "internal", json_key: "{}", **options)
    end
  end

  it "uploads to the track with release notes per locale" do
    upload_with(release_cert, notes: { "en-US" => "Faster sync.", "es-ES" => "Sincroniza antes." })

    expect(uploads.first).to include(package_name: "com.example.app", track: "internal", json_key_data: "{}",
                                     release_status: "completed", skip_upload_changelogs: false,
                                     skip_upload_metadata: true, skip_upload_images: true)
    expect(uploads.first[:seen_notes]).to eq("en-US" => "Faster sync.", "es-ES" => "Sincroniza antes.")
  end

  it "rolls out to a fraction of users" do
    upload_with(release_cert, rollout: 0.2)

    expect(uploads.first).to include(release_status: "inProgress", rollout: "0.2", skip_upload_changelogs: true)
  end

  it "refuses a bundle signed with the debug key" do
    expect { upload_with("Owner: CN=Android Debug, O=Android, C=US") }
      .to raise_error(Fastlane::MobileRelease::PlayUploadError, /debug key/)
    expect(uploads).to be_empty
  end

  it "refuses an unsigned bundle" do
    expect { upload_with("Not a signed jar file", status: 0) }
      .to raise_error(Fastlane::MobileRelease::PlayUploadError, /is not signed/)
  end

  it "refuses notes over Play's 500-character limit, naming the locale" do
    expect { upload_with(release_cert, notes: { "en-US" => "x" * 501 }) }
      .to raise_error(Fastlane::MobileRelease::PlayUploadError, /limited to 500 characters: en-US has 501/)
  end

  describe "the fastlane action" do
    let(:config_path) { File.expand_path("../../../examples/cmp/release.yml", __dir__) }

    it "uses the track and rollout from release.yml" do
      uploader = instance_double(described_class, upload: nil)

      Fastlane::Actions::MobileReleasePlayAction.run(
        { app: "north", aab: "app.aab", release_notes: nil, track: nil, config_path: config_path },
        uploader: uploader, env: { "PLAY_JSON_KEY" => "{}" }
      )

      expect(uploader).to have_received(:upload).with(
        aab: "app.aab", package: "com.example.north", track: "beta", json_key: "{}", notes: {}, rollout: 0.2
      )
    end
  end
end
