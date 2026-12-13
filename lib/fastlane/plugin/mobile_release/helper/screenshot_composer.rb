# frozen_string_literal: true

require "cgi"
require "fileutils"
require "tmpdir"
require "yaml"

module Fastlane
  module MobileRelease
    # Turns raw captures into store screenshots: a caption over a tint of the app's accent colour,
    # the capture inside a neutral phone outline (no device artwork), rendered by headless Chrome at
    # each store's exact size. Also renders Google Play's 1024x500 feature graphic from the
    # listing's name and subtitle.
    #
    # Captions come from store/<app>/<locale>/screenshots.yml: `01_dashboard: Know when every plant
    # needs water`. Output goes to the layouts deliver and supply upload:
    #   store/<app>/screenshots/ios/<locale>/<name>.png
    #   store/<app>/screenshots/android/<play locale>/images/phoneScreenshots/<name>.png
    #   store/<app>/screenshots/android/<play locale>/images/featureGraphic.png
    class ScreenshotComposer
      SIZES = { "ios" => [1320, 2868], "android" => [1080, 1920] }.freeze
      FEATURE_GRAPHIC = [1024, 500].freeze
      CHROME_CANDIDATES = ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                           "/Applications/Chromium.app/Contents/MacOS/Chromium",
                           "google-chrome", "chromium", "chromium-browser"].freeze

      def initialize(listing_dir:, accent:, shell: Shell.new, env: ENV)
        @listing_dir = listing_dir
        @accent = accent
        @shell = shell
        @env = env
      end

      # raw: { "ios" => { "en-US" => [paths] } } from ScreenshotCapture. Returns the written paths.
      def compose(raw)
        raw.flat_map do |platform, locales|
          locales.flat_map do |locale, files|
            captions = captions_for(locale)
            written = files.map { |file| compose_one(platform, locale, file, captions) }
            platform == "android" ? written + [feature_graphic(locale)] : written
          end
        end
      end

      def html(raw_file, caption, width, height)
        frame_h = (height * 0.74).round
        frame_w = (frame_h * 0.47).round.clamp(0, (width * 0.82).round)
        <<~HTML
          <!doctype html><meta charset="utf-8"><style>
          *{margin:0;box-sizing:border-box}
          body{width:#{width}px;height:#{height}px;overflow:hidden;background:#{tint(0.12)};
            font-family:-apple-system,"Helvetica Neue",Arial,sans-serif;display:flex;flex-direction:column;align-items:center}
          h1{color:#{@accent};font-size:#{(width * 0.068).round}px;font-weight:700;line-height:1.15;text-align:center;
            padding:#{(height * 0.06).round}px #{(width * 0.08).round}px 0;height:#{(height * 0.2).round}px;text-wrap:balance}
          .phone{width:#{frame_w}px;height:#{frame_h}px;border-radius:#{(frame_w * 0.12).round}px;background:#111;
            padding:#{(frame_w * 0.025).round}px}
          .phone img{width:100%;height:100%;object-fit:cover;object-position:top;border-radius:#{(frame_w * 0.1).round}px;display:block}
          </style><h1>#{CGI.escapeHTML(caption)}</h1><div class="phone"><img src="file://#{raw_file}"></div>
        HTML
      end

      def feature_graphic_html(name, subtitle)
        width, height = FEATURE_GRAPHIC
        <<~HTML
          <!doctype html><meta charset="utf-8"><style>
          *{margin:0}
          body{width:#{width}px;height:#{height}px;overflow:hidden;background:#{@accent};color:#fff;
            font-family:-apple-system,"Helvetica Neue",Arial,sans-serif;display:flex;flex-direction:column;
            justify-content:center;padding:0 80px}
          h1{font-size:88px;font-weight:700} p{font-size:36px;margin-top:16px;opacity:.9}
          </style><h1>#{CGI.escapeHTML(name)}</h1><p>#{CGI.escapeHTML(subtitle)}</p>
        HTML
      end

      private

      def compose_one(platform, locale, raw_file, captions)
        name = File.basename(raw_file, ".png")
        caption = captions.fetch(name) do
          raise BuildError, "#{caption_file(locale)}: no caption for #{name}"
        end
        width, height = SIZES.fetch(platform)
        render(html(File.expand_path(raw_file), caption, width, height), width, height, output(platform, locale, name))
      end

      def feature_graphic(locale)
        name = text(locale,
                    "name") || raise(BuildError, "#{@listing_dir}/#{locale}/name.txt is needed for the feature graphic")
        subtitle = text(locale, "subtitle") || text(locale, "short_description") || ""
        out = File.join(android_root(locale), "featureGraphic.png")
        render(feature_graphic_html(name, subtitle), *FEATURE_GRAPHIC, out)
      end

      def output(platform, locale, name)
        return File.join(@listing_dir, "screenshots", "ios", locale, "#{name}.png") if platform == "ios"

        File.join(android_root(locale), "phoneScreenshots", "#{name}.png")
      end

      def android_root(locale)
        File.join(@listing_dir, "screenshots", "android", Listing::PLAY_LOCALES.fetch(locale, locale), "images")
      end

      def render(html, width, height, out)
        FileUtils.mkdir_p(File.dirname(out))
        Dir.mktmpdir("compose") do |dir|
          page = File.join(dir, "page.html")
          File.write(page, html)
          result = @shell.run([chrome, "--headless=new", "--disable-gpu", "--hide-scrollbars",
                               "--allow-file-access-from-files", "--force-device-scale-factor=1",
                               "--window-size=#{width},#{height}", "--screenshot=#{out}", "file://#{page}"])
          unless result.success? && File.file?(out)
            raise BuildError,
                  "Chrome could not render #{out}:\n#{result.output}"
          end
        end
        out
      end

      def chrome
        @chrome ||= ([@env["CHROME_PATH"]].compact + CHROME_CANDIDATES).find do |candidate|
          candidate.include?("/") ? File.executable?(candidate) : @shell.run(["which", candidate]).success?
        end || raise(BuildError, "no Chrome or Chromium found (set CHROME_PATH)")
      end

      def captions_for(locale)
        file = caption_file(locale)
        raise BuildError, "#{file}: no captions (one line per screenshot: 01_home: Caption)" unless File.file?(file)

        (YAML.safe_load_file(file) || {}).transform_keys(&:to_s).transform_values(&:to_s)
      end

      def caption_file(locale) = File.join(@listing_dir, locale, "screenshots.yml")

      def text(locale, name)
        file = File.join(@listing_dir, locale, "#{name}.txt")
        File.file?(file) ? File.read(file).strip : nil
      end

      # The accent mixed with white: 0.12 is a pale wash behind the caption.
      def tint(amount)
        rgb = @accent.delete("#").scan(/../).map { |h| h.to_i(16) }
        "##{rgb.map { |c| format('%02x', (255 - ((255 - c) * amount)).round) }.join}"
      end
    end
  end
end
