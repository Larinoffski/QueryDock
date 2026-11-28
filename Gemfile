source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4", ">= 8.1.4.1"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use postgresql as the database for Active Record
gem "pg", "~> 1.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Use Tailwind CSS [https://github.com/rails/tailwindcss-rails]
gem "tailwindcss-rails"

# Background jobs on Redis, with cron-style schedules
gem "sidekiq"
gem "sidekiq-cron"

# Stripe API client (talks to stripe-mock locally and in tests)
gem "stripe"

# HTML parsing for the in-house SERP algorithm
gem "nokogiri"
# SAML 2.0 service provider for enterprise SSO (ADR 0035). Keep current: it has had serious CVEs.
gem "ruby-saml", "~> 1.18"

# Redis client for Action Cable and the cache store (Sidekiq uses redis-client)
gem "redis", ">= 4.0.1"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Pagination (controllers and views)
gem "pagy"

# One-line JSON request logs with the request id
gem "lograge"

# Spanish (and other) translations of Rails' own strings: validations, dates, numbers
gem "rails-i18n"

# Unsafe migrations fail instead of locking production tables
gem "strong_migrations"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false
  gem "rubocop-performance", require: false
  gem "rubocop-minitest", require: false
  gem "rubocop-capybara", require: false

  # ERB linting
  gem "erb_lint", require: false

  # Micro-benchmarks (make bench, ADR 0039)
  gem "benchmark-ips", require: false

  # N+1 queries: logged in development, raised in test
  gem "bullet"

  # Models versus schema: missing indexes, constraints, validations
  gem "database_consistency", require: false

  # Missing and unused translation keys
  gem "i18n-tasks", require: false
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"

  # Profiling: page badge, flame graphs, memory
  gem "rack-mini-profiler"
  gem "stackprof"
  gem "memory_profiler"

  # Schema comments on models, fixtures and routes (make annotate)
  gem "annotaterb", require: false

  # Fake data for seeds
  gem "faker"

  # Database health dashboard at /pghero
  gem "pghero"
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  gem "selenium-webdriver"

  # No external HTTP in tests; stripe-mock and localhost are allowed
  gem "webmock"

  # Coverage with a minimum threshold
  gem "simplecov", require: false

  # Validates real API responses against docs/openapi.yaml
  gem "json_schemer", require: false
end
