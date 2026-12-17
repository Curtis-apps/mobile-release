# frozen_string_literal: true

module Fastlane
  module MobileRelease
    # The next build number for a release, computed once and passed to every platform job.
    #
    # Store builds: one more than the highest number either store has seen for the app, so a
    # manual upload, a renamed workflow or two apps sharing a counter never collide.
    # Firebase-only builds: minutes since epoch, always above any store number.
    module BuildNumber
      PLAY_TRACKS = %w[internal alpha beta production].freeze

      module_function

      def next_store(testflight:, play:)
        [testflight, *play].compact.map(&:to_i).max.to_i + 1
      end

      def epoch_minutes(now = Time.now) = now.to_i / 60

      # Highest build numbers the stores report for one app, through fastlane's actions.
      # `testflight` and `play` are callables so tests can replay recorded answers.
      class StoreQuery
        def initialize(testflight: method(:fetch_testflight), play: method(:fetch_play))
          @testflight = testflight
          @play = play
        end

        def latest_testflight(bundle_id, api_key) = @testflight.call(bundle_id, api_key)

        def play_codes(package, json_key)
          PLAY_TRACKS.flat_map { |track| Array(@play.call(package, track, json_key)) }
        end

        private

        def fetch_testflight(bundle_id, api_key)
          FastlaneRun.call(
            Fastlane::Actions::LatestTestflightBuildNumberAction,
            app_identifier: bundle_id, api_key: api_key, initial_build_number: 0
          ).to_i
        end

        def fetch_play(package, track, json_key)
          FastlaneRun.call(
            Fastlane::Actions::GooglePlayTrackVersionCodesAction,
            package_name: package, track: track, json_key_data: json_key
          )
        rescue StandardError => e
          # A track that was never used answers "not found"; it holds no codes.
          raise unless e.message =~ /not found|does not exist|No releases/i

          []
        end
      end
    end
  end
end
