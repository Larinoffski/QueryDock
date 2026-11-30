# One-line JSON request logs with the request id (all environments except test).
Rails.application.configure do
  config.lograge.enabled = !Rails.env.test?
  config.lograge.formatter = Lograge::Formatters::Json.new
  config.lograge.custom_options = lambda do |event|
    { request_id: event.payload[:request_id], path: SensitivePath.filter(event.payload[:path]), params: event.payload[:params].except("controller", "action"), query_length: event.payload[:query_length] }.compact
  end
end
