# frozen_string_literal: true

module Fastlane
  module MobileRelease
    # Runs the app's hooks.before_build command before every build (release and screenshots):
    # generated code, configuration files written from secrets, anything the build needs first.
    #
    # The command runs in the app's directory with APP, ENVIRONMENT, PLATFORM and FLAVOR set, plus
    # everything in the environment (BUILD_SECRETS in CI). Its output streams to the log; a non-zero
    # exit stops the build.
    class Hooks
      def initialize(config, runner: ->(env, command, dir) { system(env, "sh", "-c", command, chdir: dir) })
        @config = config
        @runner = runner
      end

      def before_build(app:, environment:, platform:)
        command = @config.before_build
        return unless command

        env = { "APP" => app.name, "ENVIRONMENT" => environment.name, "PLATFORM" => platform.to_s,
                "FLAVOR" => app.flavor_for(environment.name).to_s }
        FastlaneCore::UI.message("before_build: #{command} (#{env.map { |k, v| "#{k}=#{v}" }.join(' ')})")
        return if @runner.call(env, command, File.dirname(File.expand_path(@config.path)))

        raise BuildError, "hooks.before_build failed: #{command}"
      end
    end
  end
end
