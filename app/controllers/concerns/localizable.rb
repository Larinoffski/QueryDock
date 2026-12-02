# Picks the locale per request and runs the action inside it.
#
# Order: params[:locale] -> saved user preference (hook) -> Accept-Language -> default.
# The locale is kept in generated URLs only when it came from params. A locale negotiated from
# the request headers makes the response vary on Accept-Language.
module Localizable
  extend ActiveSupport::Concern

  included do
    around_action :with_request_locale
  end

  def default_url_options
    @locale_from_params ? super.merge(locale: I18n.locale) : super
  end

  private
    def with_request_locale(&)
      locale = locale_from_params
      vary_on_accept_language unless locale
      I18n.with_locale(locale || saved_user_locale || locale_from_accept_language || I18n.default_locale, &)
    end

    def locale_from_params
      locale = available_locale(params[:locale])
      @locale_from_params = locale.present?
      locale
    end

    def vary_on_accept_language
      response.headers["Vary"] = [ response.headers["Vary"], "Accept-Language" ].compact_blank.join(", ")
    end

    # Hook for the signed-in user's saved preference. The authentication layer overrides it; nil means "no preference".
    def saved_user_locale
      nil
    end

    # "es-MX,es;q=0.9,en;q=0.8" -> the first available language by descending q.
    # Entries with q<=0 or a malformed q are ignored.
    def locale_from_accept_language
      accepted_languages.each do |language, _|
        locale = available_locale(language)
        return locale if locale
      end
      nil
    end

    def accepted_languages
      request.headers["Accept-Language"].to_s.split(",").filter_map { |entry|
        tag, quality = entry.strip.split(/\s*;\s*/, 2)
        weight = quality.nil? ? 1.0 : quality[/\Aq=(\d(?:\.\d{1,3})?)\z/, 1]&.to_f
        [ tag.to_s.split("-").first, weight ] if weight&.positive?
      }.sort_by { |_, weight| -weight }
    end

    def available_locale(candidate)
      I18n.available_locales.find { |locale| locale.to_s == candidate.to_s.downcase }
    end
end
