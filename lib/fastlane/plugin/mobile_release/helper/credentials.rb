# frozen_string_literal: true

require "json"
require "tmpdir"

module Fastlane
  module MobileRelease
    # Raised when a store credential is missing; the message names the variables to set.
    class CredentialsError < StandardError; end

    # Store credentials, read from the environment only. Nothing is ever read from release.yml.
    module Credentials
      # App Store Connect API key.
      #
      #   ASC_KEY_ID, ASC_ISSUER_ID   ids of the key
      #   ASC_KEY_CONTENT             the .p8 text, or JSON {"key_id", "issuer_id", "key"}
      #   ASC_KEY_PATH                or a path to the .p8
      #
      # Without content or path, ~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8 is used.
      AppStoreConnectKey = Data.define(:key_id, :issuer_id, :content) do
        # The hash fastlane's App Store Connect actions take as `api_key:`.
        def fastlane_api_key
          { key_id: key_id, issuer_id: issuer_id, key: content, is_key_content_base64: false,
            in_house: false, duration: 1200 }
        end

        # A 0600 .p8 file for xcodebuild's -authenticationKeyPath, removed after the block.
        def with_key_file
          Dir.mktmpdir("asc-key") do |dir|
            path = File.join(dir, "AuthKey_#{key_id}.p8")
            File.write(path, content, perm: 0o600)
            yield path
          end
        end

        def inspect = "#<AppStoreConnectKey #{key_id}>"
        alias_method :to_s, :inspect
      end

      module_function

      def app_store_connect(env = ENV)
        json = parse_json(env["ASC_KEY_CONTENT"])
        key_id = json&.fetch("key_id", nil) || env["ASC_KEY_ID"]
        issuer_id = json&.fetch("issuer_id", nil) || env["ASC_ISSUER_ID"]
        missing = { "ASC_KEY_ID" => key_id, "ASC_ISSUER_ID" => issuer_id }.select { |_, v| blank?(v) }.keys
        raise CredentialsError, "App Store Connect key: set #{missing.join(' and ')}" if missing.any?

        AppStoreConnectKey.new(key_id: key_id, issuer_id: issuer_id,
                               content: json&.fetch("key", nil) || key_content(env, key_id))
      end

      # Google Play service account JSON: PLAY_JSON_KEY (content) or PLAY_JSON_KEY_PATH.
      def play_json_key(env = ENV)
        content = env["PLAY_JSON_KEY"]
        if blank?(content) && !blank?(env["PLAY_JSON_KEY_PATH"])
          content = read(env["PLAY_JSON_KEY_PATH"],
                         "PLAY_JSON_KEY_PATH")
        end
        raise CredentialsError, "Google Play key: set PLAY_JSON_KEY or PLAY_JSON_KEY_PATH" if blank?(content)
        raise CredentialsError, "Google Play key: PLAY_JSON_KEY is not JSON" unless parse_json(content)

        content
      end

      # Firebase service account JSON: FIREBASE_SERVICE_ACCOUNT (content) or
      # FIREBASE_SERVICE_ACCOUNT_PATH.
      def firebase_service_account(env = ENV)
        content = env["FIREBASE_SERVICE_ACCOUNT"]
        if blank?(content) && !blank?(env["FIREBASE_SERVICE_ACCOUNT_PATH"])
          content = read(env["FIREBASE_SERVICE_ACCOUNT_PATH"], "FIREBASE_SERVICE_ACCOUNT_PATH")
        end
        if blank?(content)
          raise CredentialsError, "Firebase: set FIREBASE_SERVICE_ACCOUNT or FIREBASE_SERVICE_ACCOUNT_PATH"
        end
        raise CredentialsError, "Firebase: FIREBASE_SERVICE_ACCOUNT is not JSON" unless parse_json(content)

        content
      end

      def key_content(env, key_id)
        content = env["ASC_KEY_CONTENT"]
        return content unless blank?(content)
        return read(env["ASC_KEY_PATH"], "ASC_KEY_PATH") unless blank?(env["ASC_KEY_PATH"])

        default = File.join(Dir.home, ".appstoreconnect", "private_keys", "AuthKey_#{key_id}.p8")
        return File.read(default) if File.exist?(default)

        raise CredentialsError, "App Store Connect key: set ASC_KEY_CONTENT or ASC_KEY_PATH, or save #{default}"
      end

      def read(path, name)
        raise CredentialsError, "#{name}: #{path} not found" unless File.exist?(path)

        File.read(path)
      end

      def parse_json(text)
        return nil if blank?(text) || !text.lstrip.start_with?("{")

        JSON.parse(text)
      rescue JSON::ParserError
        nil
      end

      def blank?(value) = value.nil? || value.to_s.strip.empty?
    end
  end
end
