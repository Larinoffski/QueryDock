# syntax=docker/dockerfile:1
# check=error=true
#
# Targets: dev (compose, code bind-mounted) and prod (compose staging/production).
#   docker build --target dev  -t querydock:dev .
#   docker build --target prod -t querydock:prod .

ARG RUBY_VERSION=3.4

# Runtime libraries shared by every target.
FROM docker.io/library/ruby:${RUBY_VERSION}-slim AS base
WORKDIR /rails
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y curl libjemalloc2 libyaml-0-2 postgresql-client && \
    ln -s /usr/lib/$(uname -m)-linux-gnu/libjemalloc.so.2 /usr/local/lib/libjemalloc.so && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives
ENV BUNDLE_PATH="/usr/local/bundle" \
    LD_PRELOAD="/usr/local/lib/libjemalloc.so"

# Compilers and headers for native gems (pg, psych, bootsnap); all gem groups installed.
FROM base AS build
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y build-essential git libpq-dev libyaml-dev pkg-config && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives
COPY Gemfile Gemfile.lock ./
RUN bundle install && \
    rm -rf "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git

# Development: gems are baked into the image, the code is bind-mounted over /rails by compose.
FROM build AS dev
# PostgreSQL 18 client from the PGDG repository: Debian ships 17, and pg_dump (db/structure.sql)
# refuses to dump a newer server.
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y gnupg && \
    curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc | gpg --dearmor -o /usr/share/keyrings/pgdg.gpg && \
    echo "deb [signed-by=/usr/share/keyrings/pgdg.gpg] https://apt.postgresql.org/pub/repos/apt trixie-pgdg main" > /etc/apt/sources.list.d/pgdg.list && \
    apt-get update -qq && \
    apt-get install --no-install-recommends -y postgresql-client-18 && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives
# Chromium and its driver for system tests (headless, in the container).
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y chromium chromium-driver && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives
ENV RAILS_ENV="development"
COPY . .
EXPOSE 3000
CMD ["bin/rails", "server", "-b", "0.0.0.0"]

# Production build: drop development and test gems, precompile assets.
FROM build AS release
ENV RAILS_ENV="production" \
    BUNDLE_WITHOUT="development:test"
RUN bundle clean --force
COPY . .
RUN bundle exec bootsnap precompile -j 1 --gemfile app/ lib/
# The assets task boots the app, so the required variables get build-time placeholders.
RUN SECRET_KEY_BASE_DUMMY=1 DB_HOST=build DB_PORT=5432 DB_NAME=build DB_USER=build DB_PASSWORD=build \
    REDIS_URL=redis://build:6379/0 STRIPE_API_KEY=build STRIPE_API_BASE=http://build \
    STRIPE_WEBHOOK_SECRET=build APP_HOSTS=build API_RATE_LIMIT=60 API_RATE_WINDOW_SECONDS=60 \
    API_ORG_RATE_LIMIT=300 API_IP_RATE_LIMIT=600 API_IP_RATE_WINDOW_SECONDS=60 SSO_ALLOW_INTERNAL_METADATA_HOSTS=false \
    STRIPE_PRICE_PRO_BASE=build STRIPE_PRICE_PRO_METERED=build STRIPE_METER_EVENT_NAME=build \
    STRIPE_PAST_DUE_GRACE_DAYS=7 ./bin/rails assets:precompile

# Production: runtime libraries, gems and the precompiled app, as a non-root user.
FROM base AS prod
ENV RAILS_ENV="production" \
    BUNDLE_WITHOUT="development:test"
RUN groupadd --system --gid 1000 rails && \
    useradd rails --uid 1000 --gid 1000 --create-home --shell /bin/bash
COPY --chown=rails:rails --from=release "${BUNDLE_PATH}" "${BUNDLE_PATH}"
COPY --chown=rails:rails --from=release /rails /rails
USER 1000:1000
EXPOSE 3000
CMD ["bin/rails", "server", "-b", "0.0.0.0"]
