redis_config = { url: ENV.fetch("REDIS_URL") }

Sidekiq.configure_server { |config| config.redis = redis_config }
Sidekiq.configure_client { |config| config.redis = redis_config }
