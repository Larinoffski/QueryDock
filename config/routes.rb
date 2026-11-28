require "sidekiq/web" if Rails.env.development?

Rails.application.routes.draw do
  # Health check for load balancers and uptime monitors: 200 when the app boots, 500 otherwise.
  get "up" => "rails/health#show", as: :rails_health_check

  # Ops dashboards (gems are development-only). TODO:replace the development-only
  # constraint with an admin authentication constraint and load the gems in every environment.
  if Rails.env.development?
    constraints(->(_request) { Rails.env.development? }) do
      mount PgHero::Engine, at: "/pghero"
      mount Sidekiq::Web, at: "/sidekiq"
    end
  end

  get "about" => "home#about"
  root "home#index"
end
