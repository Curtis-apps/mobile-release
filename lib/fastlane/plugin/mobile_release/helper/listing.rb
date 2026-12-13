# frozen_string_literal: true

require "yaml"
require "fileutils"

module Fastlane
  module MobileRelease
    class ListingError < StandardError; end

    # The store listing of one app, kept in the app's repository:
    #
    #   store/<app>/
    #     <locale>/name.txt subtitle.txt short_description.txt description.txt keywords.txt
    #              promotional_text.txt release_notes.txt
    #     urls.yml       privacy, support, marketing
    #     category.yml   ios: { primary, secondary }
    #     review.yml     App Review contact and notes; the demo password comes from the
    #                    environment variable named in demo_password_env, never from the file
    #
    # One tree feeds both stores: Listing#write_deliver and #write_supply generate the folder
    # layouts fastlane's deliver (App Store) and supply (Google Play) read.
    class Listing
      TEXTS = %w[name subtitle short_description description keywords promotional_text release_notes].freeze
      # Limits in characters, from each store's own documentation.
      APP_STORE_LIMITS = { "name" => 30, "subtitle" => 30, "keywords" => 100, "promotional_text" => 170,
                           "description" => 4000, "release_notes" => 4000 }.freeze
      PLAY_LIMITS = { "name" => 30, "short_description" => 80, "description" => 4000, "release_notes" => 500 }.freeze
      # Locale codes that differ between the stores (App Store => Google Play).
      PLAY_LOCALES = { "zh-Hans" => "zh-CN", "zh-Hant" => "zh-TW", "es-MX" => "es-419", "no" => "no-NO" }.freeze
      URLS = %w[privacy support marketing].freeze
      REVIEW = %w[first_name last_name phone_number email_address demo_user demo_password_env notes].freeze

      Locale = Data.define(:code, :texts)

      attr_reader :dir, :locales, :urls, :ios_categories, :review

      def self.load(root, app) = new(File.join(root, "store", app))

      def initialize(dir)
        raise ListingError, "#{dir}: no store listing (see docs/adoption.md)" unless File.directory?(dir)

        @dir = dir
        @urls = yaml("urls.yml", URLS)
        @ios_categories = yaml("category.yml", %w[ios]).fetch("ios", {}).transform_keys(&:to_s)
        @review = yaml("review.yml", REVIEW)
        @locales = Dir[File.join(dir, "*/")].map { |d| File.basename(d) }.sort.map { |code| load_locale(code) }
        raise ListingError, "#{dir}: no locale folders (e.g. #{dir}/en-US/)" if @locales.empty?
      end

      # Every text over a store's limit, as "<locale>/<file>: <n> characters, App Store allows <max>".
      def problems
        locales.flat_map do |locale|
          { "App Store" => APP_STORE_LIMITS, "Google Play" => PLAY_LIMITS }.flat_map do |store, limits|
            limits.filter_map do |field, max|
              text = locale.texts[field]
              next unless text && text.length > max

              "#{locale.code}/#{field}.txt: #{text.length} characters, #{store} allows #{max}"
            end
          end
        end
      end

      def validate!
        found = problems
        raise ListingError, "#{dir}: #{found.join('; ')}" if found.any?

        self
      end

      # deliver's metadata layout. The demo password is read from the environment at this point.
      def write_deliver(out, env: ENV)
        validate!
        locales.each do |locale|
          write_texts(File.join(out, locale.code), locale.texts.slice(*APP_STORE_LIMITS.keys))
          write_texts(File.join(out, locale.code), "privacy_url" => urls["privacy"], "support_url" => urls["support"],
                                                   "marketing_url" => urls["marketing"])
        end
        write_texts(out, "primary_category" => ios_categories["primary"],
                         "secondary_category" => ios_categories["secondary"])
        write_texts(File.join(out, "review_information"), review_texts(env))
        out
      end

      # supply's metadata layout (texts and release notes; images belong to the screenshots step).
      def write_supply(out)
        validate!
        locales.each do |locale|
          folder = File.join(out, PLAY_LOCALES.fetch(locale.code, locale.code))
          write_texts(folder, "title" => locale.texts["name"], "short_description" => locale.texts["short_description"],
                              "full_description" => locale.texts["description"])
          write_texts(File.join(folder, "changelogs"), "default" => locale.texts["release_notes"])
        end
        out
      end

      private

      def load_locale(code)
        folder = File.join(dir, code)
        unknown = Dir[File.join(folder, "*.txt")].map { |f| File.basename(f, ".txt") } - TEXTS
        if unknown.any?
          raise ListingError,
                "#{folder}: unknown file #{unknown.first}.txt (allowed: #{TEXTS.join(', ')})"
        end

        Locale.new(code: code, texts: TEXTS.to_h { |name| [name, read(File.join(folder, "#{name}.txt"))] }.compact)
      end

      def read(path)
        return nil unless File.file?(path)

        text = File.read(path).strip
        text.empty? ? nil : text
      end

      def yaml(name, allowed)
        path = File.join(dir, name)
        return {} unless File.file?(path)

        data = YAML.safe_load_file(path) || {}
        raise ListingError, "#{path}: must be a mapping" unless data.is_a?(Hash)

        unknown = data.keys.map(&:to_s) - allowed
        raise ListingError, "#{path}: unknown key #{unknown.first} (allowed: #{allowed.join(', ')})" if unknown.any?

        data.transform_keys(&:to_s)
      end

      def review_texts(env)
        texts = review.except("demo_password_env").transform_values(&:to_s)
        variable = review["demo_password_env"]
        return texts unless variable

        password = env[variable].to_s
        raise ListingError, "review.yml names #{variable} for the demo password, but it is not set" if password.empty?

        texts.merge("demo_password" => password)
      end

      def write_texts(folder, texts)
        texts.each do |name, text|
          next if text.nil? || text.to_s.strip.empty?

          FileUtils.mkdir_p(folder)
          File.write(File.join(folder, "#{name}.txt"), "#{text.to_s.strip}\n")
        end
      end
    end
  end
end
