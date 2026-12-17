# frozen_string_literal: true

require "tmpdir"
require "stringio"

module Fastlane
  module MobileRelease
    # Uploads the listing in store/<app>/ only when its texts differ from what the store shows.
    #
    # The store's current texts are read first (App Store Connect API, Google Play edits API) and
    # compared field by field; nothing is uploaded when they match, so a release that does not
    # touch the listing leaves it alone. Release notes are not part of this: they travel with the
    # binary (TestFlight, Play release).
    class ListingSync
      Result = Data.define(:platform, :changes) do
        def uploaded? = changes.any?
      end

      # App Store localised fields compared, as deliver file names.
      APP_STORE_FIELDS = %w[name subtitle description keywords promotional_text privacy_url support_url
                            marketing_url].freeze
      PLAY_FIELDS = %w[title short_description full_description].freeze
      BLOCKING_STATES = %w[WAITING_FOR_REVIEW IN_REVIEW PENDING_DEVELOPER_RELEASE PROCESSING_FOR_APP_STORE].freeze

      def initialize(app_store: AppStoreConnect.new, play: GooglePlay.new,
                     deliver: ->(o) { FastlaneRun.call(Fastlane::Actions::DeliverAction, o) },
                     supply: ->(o) { FastlaneRun.call(Fastlane::Actions::UploadToPlayStoreAction, o) })
        @app_store = app_store
        @play = play
        @deliver = deliver
        @supply = supply
      end

      def sync_ios(listing, bundle_id:, version:, key:, env: ENV)
        Dir.mktmpdir("deliver") do |out|
          listing.write_deliver(out, env: env)
          current = @app_store.texts(bundle_id, key)
          changes = diff(read_locales(out, APP_STORE_FIELDS), current)
          if changes.any?
            check_editable(@app_store.version_states(bundle_id, key), version)
            @deliver.call(deliver_options(out, bundle_id, version, key))
          end
          Result.new(platform: "ios", changes: changes)
        end
      end

      def sync_android(listing, package:, json_key:)
        Dir.mktmpdir("supply") do |out|
          listing.write_supply(out)
          changes = diff(read_locales(out, PLAY_FIELDS), @play.texts(package, json_key))
          @supply.call(supply_options(out, package, json_key)) if changes.any?
          Result.new(platform: "android", changes: changes)
        end
      end

      # ["en-US/description", ...] for every field whose text differs from the store's.
      def diff(wanted, current)
        wanted.flat_map do |locale, fields|
          fields.filter_map do |field, text|
            "#{locale}/#{field}" unless normalize(current.dig(locale, field)) == normalize(text)
          end
        end
      end

      # A version in review cannot be edited; say so before uploading anything.
      def check_editable(states, version)
        blocking = states.select { |v, state| v == version && BLOCKING_STATES.include?(state) }
        return if blocking.empty?

        raise ListingError, "App Store version #{version} is #{blocking.values.first} and cannot be edited"
      end

      private

      def normalize(text) = text.to_s.strip.gsub("\r\n", "\n")

      def read_locales(out, fields)
        folders = Dir[File.join(out, "*/")].reject { |folder| File.basename(folder) == "review_information" }
        locales = folders.to_h { |folder| [File.basename(folder), read_fields(folder, fields)] }
        locales.reject { |_, texts| texts.empty? }
      end

      def read_fields(folder, fields)
        fields.filter_map do |field|
          file = File.join(folder, "#{field}.txt")
          [field, File.read(file)] if File.file?(file)
        end.to_h
      end

      def deliver_options(out, bundle_id, version, key)
        { api_key: key.fastlane_api_key, app_identifier: bundle_id, app_version: version, metadata_path: out,
          skip_binary_upload: true, skip_screenshots: true, skip_metadata: false, skip_app_version_update: false,
          submit_for_review: false, automatic_release: false, run_precheck_before_submit: false, force: true,
          ignore_language_directory_validation: false }
      end

      def supply_options(out, package, json_key)
        { package_name: package, json_key_data: json_key, metadata_path: out, skip_upload_apk: true,
          skip_upload_aab: true, skip_upload_changelogs: true, skip_upload_images: true,
          skip_upload_screenshots: true, skip_upload_metadata: false }
      end

      # Current App Store texts through the App Store Connect API.
      class AppStoreConnect
        def texts(bundle_id, key)
          app = find(bundle_id, key)
          texts = Hash.new { |h, k| h[k] = {} }
          app_info_texts(app, texts)
          version_texts(app, texts)
          texts
        end

        # { "1.4.0" => "IN_REVIEW", ... }
        def version_states(bundle_id, key)
          find(bundle_id, key).get_app_store_versions.to_h { |v| [v.version_string, v.app_store_state] }
        end

        private

        def app_info_texts(app, texts)
          info = app.fetch_edit_app_info || app.fetch_live_app_info
          info&.get_app_info_localizations&.each do |l|
            texts[l.locale].merge!("name" => l.name, "subtitle" => l.subtitle, "privacy_url" => l.privacy_policy_url)
          end
        end

        def version_texts(app, texts)
          version = app.get_edit_app_store_version || app.get_latest_app_store_version
          version&.get_app_store_version_localizations&.each do |l|
            texts[l.locale].merge!("description" => l.description, "keywords" => l.keywords,
                                   "promotional_text" => l.promotional_text, "support_url" => l.support_url,
                                   "marketing_url" => l.marketing_url)
          end
        end

        def find(bundle_id, key)
          require "spaceship"
          Spaceship::ConnectAPI.token = Spaceship::ConnectAPI::Token.create(**key.fastlane_api_key.except(:in_house))
          Spaceship::ConnectAPI::App.find(bundle_id) || raise(ListingError, "no App Store Connect app #{bundle_id}")
        end
      end

      # Current Google Play texts through a read-only edit that is always discarded.
      class GooglePlay
        def texts(package, json_key)
          require "supply"
          client = Supply::Client.new(service_account_json: StringIO.new(json_key), params: { timeout: 300 })
          client.begin_edit(package_name: package)
          client.listings.to_h do |l|
            [l.language, { "title" => l.title, "short_description" => l.short_description,
                           "full_description" => l.full_description }]
          end
        ensure
          client&.abort_current_edit
        end
      end
    end
  end
end
