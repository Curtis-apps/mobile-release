# frozen_string_literal: true

require "open3"

module Fastlane
  module MobileRelease
    # Runs commands without a shell (argument arrays only), streams nothing secret, and retries
    # when a transient error from Apple's or Google's services shows in the output.
    class Shell
      Result = Data.define(:status, :output) do
        def success? = status.zero?
      end

      TRANSIENT = [
        /The request timed out/i,
        /The network connection was lost/i,
        /Could not connect to the server/i,
        /NSURLErrorDomain/,
        /HTTP status code: 5\d\d/i
      ].freeze

      def initialize(runner: method(:capture), sleeper: ->(seconds) { sleep(seconds) })
        @runner = runner
        @sleeper = sleeper
      end

      def run(command) = @runner.call(command)

      # Retries up to `attempts` times when the output matches a transient error, waiting
      # 15 s, 30 s, ... between attempts. Any other failure is returned at once.
      def run_with_retry(command, attempts: 3)
        attempts.times do |i|
          result = run(command)
          return result if result.success? || !transient?(result.output) || i == attempts - 1

          wait = 15 * (i + 1)
          FastlaneCore::UI.important("Transient error from the store, retrying in #{wait}s (#{i + 2}/#{attempts})")
          @sleeper.call(wait)
        end
      end

      def transient?(output) = TRANSIENT.any? { |pattern| output.match?(pattern) }

      private

      def capture(command)
        output, status = Open3.capture2e(*command)
        Result.new(status: status.exitstatus || 1, output: output)
      end
    end
  end
end
