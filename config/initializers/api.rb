# Search API limits from the environment (ADR 0014): requests per API key per window.
Rails.application.configure do
  config.x.api.rate_limit = ENV.fetch("API_RATE_LIMIT").to_i
  config.x.api.rate_window = ENV.fetch("API_RATE_WINDOW_SECONDS").to_i.seconds
end
