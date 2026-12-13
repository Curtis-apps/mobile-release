# frozen_string_literal: true

require "fileutils"
require "anthropic"

module Fastlane
  module MobileRelease
    # Store release notes ("What's New", Google Play release notes) drafted from the changelog's
    # user-visible entries, one text per locale, within the tightest store limit (Google Play's
    # 500 characters). The draft lands in store/<app>/<locale>/release_notes.txt inside the release
    # pull request, so a person reviews it like code.
    #
    # With ANTHROPIC_API_KEY set, Claude writes the copy; without it, or when Claude's text cannot
    # be used, the draft is the plain list of entry titles.
    class StoreNotes
      LIMIT = Listing::PLAY_LIMITS.fetch("release_notes")
      DEFAULT_MODEL = "claude-opus-5-5"
      SYSTEM = <<~PROMPT
        You write the "What's new" text of a mobile app's store listing, read by people deciding
        whether to update. You get the changes of one release, written by developers.

        Write for the app's users, in the language of the locale you are given. Say what they can
        now do or what works better, in plain words, most noticeable first. Leave out internal
        names, ticket numbers, refactors and anything a user cannot see. Short sentences or a short
        list with "•" bullets; no headings, no markdown, no emoji, no greeting, no sign-off.
        Never invent a change that is not in the list. Stay under the character limit you are given.
        Reply with the text only.
      PROMPT

      def initialize(env: ENV, client: nil)
        @api_key = env["ANTHROPIC_API_KEY"].to_s
        @model = env["MOBILE_RELEASE_NOTES_MODEL"].to_s.empty? ? DEFAULT_MODEL : env["MOBILE_RELEASE_NOTES_MODEL"]
        @client = client
      end

      # { "en-US" => "...", "es-ES" => "..." }
      def draft(entries, locales)
        return locales.to_h { |locale| [locale, ""] } if entries.empty?

        locales.to_h { |locale| [locale, written(entries, locale) || plain(entries)] }
      end

      def write(drafts, listing_dir)
        drafts.each do |locale, text|
          folder = File.join(listing_dir, locale)
          FileUtils.mkdir_p(folder)
          File.write(File.join(folder, "release_notes.txt"), "#{text.strip}\n")
        end
      end

      # The entry titles as a list, dropping the last ones until it fits.
      def plain(entries)
        lines = entries.map { |e| "• #{e.title}" }
        lines.pop while lines.join("\n").length > LIMIT && lines.size > 1
        lines.join("\n")[0, LIMIT]
      end

      private

      def written(entries, locale)
        return nil if @api_key.empty? && @client.nil?

        text = ask(entries, locale)
        text = ask(entries, locale, shorter: text.length) if text && text.length > LIMIT
        usable?(text) ? text : nil
      rescue Anthropic::Errors::APIError => e
        FastlaneCore::UI.important("Claude could not draft the #{locale} notes (#{e.class.name.split('::').last}); " \
                                   "using the plain list")
        nil
      end

      def usable?(text) = !text.nil? && !text.empty? && text.length <= LIMIT

      def ask(entries, locale, shorter: nil)
        changes = entries.map { |e| "- #{e.title}" }.join("\n")
        request = "Locale: #{locale}\nCharacter limit: #{LIMIT}\n\nChanges:\n#{changes}"
        request += "\n\nYour previous text had #{shorter} characters; write it shorter." if shorter
        message = client.messages.create(
          model: @model.to_sym, max_tokens: 2000, output_config: { effort: "medium" },
          system_: [{ type: "text", text: SYSTEM }], messages: [{ role: "user", content: request }]
        )
        return nil if message.stop_reason == :refusal

        message.content.select { |block| block.type == :text }.map(&:text).join.strip
      end

      def client
        @client ||= Anthropic::Client.new(api_key: @api_key)
      end
    end
  end
end
