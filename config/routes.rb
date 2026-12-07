# == Route Map
#
# Routes for application:
#                            Prefix Verb   URI Pattern                                                                                       Controller#Action
#                       new_session GET    /session/new(.:format)                                                                            sessions#new
#                           session DELETE /session(.:format)                                                                                sessions#destroy
#                                   POST   /session(.:format)                                                                                sessions#create
#                  new_registration GET    /registration/new(.:format)                                                                       registrations#new
#                      registration POST   /registration(.:format)                                                                           registrations#create
#                         passwords POST   /passwords(.:format)                                                                              passwords#create
#                      new_password GET    /passwords/new(.:format)                                                                          passwords#new
#                     edit_password GET    /passwords/:token/edit(.:format)                                                                  passwords#edit
#                          password PATCH  /passwords/:token(.:format)                                                                       passwords#update
#                                   PUT    /passwords/:token(.:format)                                                                       passwords#update
#                rails_health_check GET    /up(.:format)                                                                                     rails/health#show
#                           pg_hero        /pghero                                                                                           PgHero::Engine
#                       sidekiq_web        /sidekiq                                                                                          Sidekiq::Web
#                         dashboard GET    /dashboard(.:format)                                                                              dashboards#show
#                          api_keys GET    /api-keys(.:format)                                                                               api_keys#index
#                                   POST   /api-keys(.:format)                                                                               api_keys#create
#                       new_api_key GET    /api-keys/new(.:format)                                                                           api_keys#new
#                           api_key DELETE /api-keys/:id(.:format)                                                                           api_keys#destroy
#                        playground GET    /playground(.:format)                                                                             playgrounds#show
#                                   POST   /playground(.:format)                                                                             playgrounds#create
#                      audit_events GET    /audit-log(.:format)                                                                              audit_events#index
#                     edit_settings GET    /settings/edit(.:format)                                                                          settings#edit
#                          settings PATCH  /settings(.:format)                                                                               settings#update
#                                   PUT    /settings(.:format)                                                                               settings#update
#                     organizations POST   /organizations(.:format)                                                                          organizations#create
#                  new_organization GET    /organizations/new(.:format)                                                                      organizations#new
#                 edit_organization GET    /organization/edit(.:format)                                                                      organizations#edit
#                      organization PATCH  /organization(.:format)                                                                           organizations#update
#                                   PUT    /organization(.:format)                                                                           organizations#update
#              current_organization PATCH  /current_organization(.:format)                                                                   current_organizations#update
#                                   PUT    /current_organization(.:format)                                                                   current_organizations#update
#                           members GET    /members(.:format)                                                                                memberships#index
#                            member PATCH  /members/:id(.:format)                                                                            memberships#update
#                                   PUT    /members/:id(.:format)                                                                            memberships#update
#                                   DELETE /members/:id(.:format)                                                                            memberships#destroy
#                       invitations POST   /invitations(.:format)                                                                            invitations#create
#                        invitation DELETE /invitations/:id(.:format)                                                                        invitations#destroy
#                           billing GET    /billing(.:format)                                                                                billings#show
#                  billing_checkout POST   /billing/checkout(.:format)                                                                       billing/checkouts#create
#                    billing_portal POST   /billing/portal(.:format)                                                                         billing/portals#create
#                   stripe_webhooks POST   /stripe/webhooks(.:format)                                                                        stripe_webhooks#create
#             invitation_acceptance GET    /invitations/:token(.:format)                                                                     invitation_acceptances#show
#                                   POST   /invitations/:token(.:format)                                                                     invitation_acceptances#create
#                           new_sso GET    /sso/new(.:format)                                                                                sso/sessions#new
#                               sso POST   /sso(.:format)                                                                                    sso/sessions#create
#                      sso_metadata GET    /sso/:organization_slug/metadata(.:format)                                                        sso/metadata#show
#                           sso_acs POST   /sso/:organization_slug/acs(.:format)                                                             sso/assertions#create
#   refresh_metadata_sso_connection POST   /settings/sso/refresh_metadata(.:format)                                                          sso_connections#refresh_metadata
#         scim_token_sso_connection POST   /settings/sso/scim_token(.:format)                                                                sso_connections#scim_token
#                    sso_connection GET    /settings/sso(.:format)                                                                           sso_connections#show
#                                   PATCH  /settings/sso(.:format)                                                                           sso_connections#update
#                                   PUT    /settings/sso(.:format)                                                                           sso_connections#update
#       verify_admin_sso_connection POST   /admin/sso-connections/:id/verify(.:format)                                                       admin/sso_connections#verify
#             admin_sso_connections GET    /admin/sso-connections(.:format)                                                                  admin/sso_connections#index
#        scim_ServiceProviderConfig GET    /scim/v2/ServiceProviderConfig(.:format)                                                          scim/v2/discovery#service_provider_config
#                scim_ResourceTypes GET    /scim/v2/ResourceTypes(.:format)                                                                  scim/v2/discovery#resource_types
#                              scim GET    /scim/v2/ResourceTypes/:id(.:format)                                                              scim/v2/discovery#resource_type
#                      scim_Schemas GET    /scim/v2/Schemas(.:format)                                                                        scim/v2/discovery#schemas
#                                   GET    /scim/v2/Schemas/:id(.:format)                                                                    scim/v2/discovery#schema {id: /[^\/]+/}
#                        scim_users GET    /scim/v2/Users(.:format)                                                                          scim/v2/users#index
#                                   POST   /scim/v2/Users(.:format)                                                                          scim/v2/users#create
#                         scim_user GET    /scim/v2/Users/:id(.:format)                                                                      scim/v2/users#show
#                                   DELETE /scim/v2/Users/:id(.:format)                                                                      scim/v2/users#destroy
#                                   PATCH  /scim/v2/Users/:id(.:format)                                                                      scim/v2/users#update
#                                   PUT    /scim/v2/Users/:id(.:format)                                                                      scim/v2/users#replace
#                                          /scim/v2/*path(.:format)                                                                          scim/v2/discovery#not_found
#                        v1_results GET    /v1/results(.:format)                                                                             v1/results#show
#                                v1        /v1/*path(.:format)                                                                               v1/errors#not_found
#                          api_docs GET    /docs(.:format)                                                                                   api_docs#show
#                  api_docs_openapi GET    /docs/openapi.yaml                                                                                api_docs#openapi
#                             about GET    /about(.:format)                                                                                  home#about
#                              root GET    /                                                                                                 home#index
#  turbo_recede_historical_location GET    /recede_historical_location(.:format)                                                             turbo/native/navigation#recede
#  turbo_resume_historical_location GET    /resume_historical_location(.:format)                                                             turbo/native/navigation#resume
# turbo_refresh_historical_location GET    /refresh_historical_location(.:format)                                                            turbo/native/navigation#refresh
#                rails_service_blob GET    /rails/active_storage/blobs/redirect/:signed_id/*filename(.:format)                               active_storage/blobs/redirect#show
#          rails_service_blob_proxy GET    /rails/active_storage/blobs/proxy/:signed_id/*filename(.:format)                                  active_storage/blobs/proxy#show
#                                   GET    /rails/active_storage/blobs/:signed_id/*filename(.:format)                                        active_storage/blobs/redirect#show
#         rails_blob_representation GET    /rails/active_storage/representations/redirect/:signed_blob_id/:variation_key/*filename(.:format) active_storage/representations/redirect#show
#   rails_blob_representation_proxy GET    /rails/active_storage/representations/proxy/:signed_blob_id/:variation_key/*filename(.:format)    active_storage/representations/proxy#show
#                                   GET    /rails/active_storage/representations/:signed_blob_id/:variation_key/*filename(.:format)          active_storage/representations/redirect#show
#                rails_disk_service GET    /rails/active_storage/disk/:encoded_key/*filename(.:format)                                       active_storage/disk#show
#         update_rails_disk_service PUT    /rails/active_storage/disk/:encoded_token(.:format)                                               active_storage/disk#update
#              rails_direct_uploads POST   /rails/active_storage/direct_uploads(.:format)                                                    active_storage/direct_uploads#create
#
# Routes for PgHero::Engine:
#                    Prefix Verb URI Pattern                                      Controller#Action
#                     space GET  (/:database)/space(.:format)                     pg_hero/home#space
#            relation_space GET  (/:database)/space/:relation(.:format)           pg_hero/home#relation_space
#               index_bloat GET  (/:database)/index_bloat(.:format)               pg_hero/home#index_bloat
#              live_queries GET  (/:database)/live_queries(.:format)              pg_hero/home#live_queries
#                   queries GET  (/:database)/queries(.:format)                   pg_hero/home#queries
#                show_query GET  (/:database)/queries/:query_hash(.:format)       pg_hero/home#show_query
#                    system GET  (/:database)/system(.:format)                    pg_hero/home#system
#                 cpu_usage GET  (/:database)/cpu_usage(.:format)                 pg_hero/home#cpu_usage
#          connection_stats GET  (/:database)/connection_stats(.:format)          pg_hero/home#connection_stats
#     replication_lag_stats GET  (/:database)/replication_lag_stats(.:format)     pg_hero/home#replication_lag_stats
#                load_stats GET  (/:database)/load_stats(.:format)                pg_hero/home#load_stats
#          free_space_stats GET  (/:database)/free_space_stats(.:format)          pg_hero/home#free_space_stats
#                   explain GET  (/:database)/explain(.:format)                   pg_hero/home#explain
#                      tune GET  (/:database)/tune(.:format)                      pg_hero/home#tune
#               connections GET  (/:database)/connections(.:format)               pg_hero/home#connections
#               maintenance GET  (/:database)/maintenance(.:format)               pg_hero/home#maintenance
#                      kill POST (/:database)/kill(.:format)                      pg_hero/home#kill
# kill_long_running_queries POST (/:database)/kill_long_running_queries(.:format) pg_hero/home#kill_long_running_queries
#                  kill_all POST (/:database)/kill_all(.:format)                  pg_hero/home#kill_all
#        enable_query_stats POST (/:database)/enable_query_stats(.:format)        pg_hero/home#enable_query_stats
#                           POST (/:database)/explain(.:format)                   pg_hero/home#explain
#         reset_query_stats POST (/:database)/reset_query_stats(.:format)         pg_hero/home#reset_query_stats
#              system_stats GET  (/:database)/system_stats(.:format)              redirect(301, system)
#               query_stats GET  (/:database)/query_stats(.:format)               redirect(301, queries)
#                      root GET  /(:database)(.:format)                           pg_hero/home#index

require "sidekiq/web" if Rails.env.development?

Rails.application.routes.draw do
  resource :session, only: %i[ new create destroy ]
  resource :registration, only: %i[ new create ]
  resources :passwords, param: :token, only: %i[ new create edit update ]

  # Health check for load balancers and uptime monitors: 200 when the app boots, 500 otherwise.
  get "up" => "rails/health#show", as: :rails_health_check

  # Ops dashboards for platform staff (users.admin). Their gems are development-only, so the routes
  # exist only in development as well.
  if Rails.env.development?
    constraints(AdminConstraint.new) do
      mount PgHero::Engine, at: "/pghero"
      mount Sidekiq::Web, at: "/sidekiq"
    end
  end

  # The product UI: dashboard, API keys, playground and audit log (the billing page is below).
  resource :dashboard, only: :show
  resources :api_keys, path: "api-keys", only: %i[ index new create destroy ]
  resource :playground, only: %i[ show create ]
  resources :audit_events, path: "audit-log", only: :index

  resource :settings, only: %i[ edit update ]
  resources :organizations, only: %i[ new create ]
  resource :organization, only: %i[ edit update ]
  resource :current_organization, only: :update
  resources :members, controller: "memberships", only: %i[ index update destroy ]
  resources :invitations, only: %i[ create destroy ]

  # Billing: the page, redirects to Stripe-hosted Checkout and Customer Portal, and Stripe's webhook.
  resource :billing, only: :show
  namespace :billing do
    resource :checkout, only: :create
    resource :portal, only: :create
  end
  post "stripe/webhooks", to: "stripe_webhooks#create", as: :stripe_webhooks
  get "invitations/:token", to: "invitation_acceptances#show", as: :invitation_acceptance
  post "invitations/:token", to: "invitation_acceptances#create"

  # Enterprise SSO: SP-initiated SAML sign-in, per-organization SP metadata and ACS (ADR 0035).
  get "sso/new", to: "sso/sessions#new", as: :new_sso
  post "sso", to: "sso/sessions#create", as: :sso
  get "sso/:organization_slug/metadata", to: "sso/metadata#show", as: :sso_metadata
  post "sso/:organization_slug/acs", to: "sso/assertions#create", as: :sso_acs
  resource :sso_connection, path: "settings/sso", only: %i[ show update ] do
    post :refresh_metadata
    post :scim_token
  end

  # Platform staff (users.admin): SSO domain verification across organizations (ADR 0036).
  namespace :admin do
    resources :sso_connections, path: "sso-connections", only: :index do
      post :verify, on: :member
    end
  end

  # SCIM 2.0, authenticated with the organization's SCIM token (ADR 0037).
  scope "scim/v2", module: "scim/v2", as: :scim do
    get "ServiceProviderConfig", to: "discovery#service_provider_config"
    get "ResourceTypes", to: "discovery#resource_types"
    get "ResourceTypes/:id", to: "discovery#resource_type"
    get "Schemas", to: "discovery#schemas"
    get "Schemas/:id", to: "discovery#schema", constraints: { id: /[^\/]+/ }
    resources :users, path: "Users", only: %i[ index show create destroy ]
    patch "Users/:id", to: "users#update"
    put "Users/:id", to: "users#replace"
    match "*path", to: "discovery#not_found", via: :all
  end

  # JSON API, authenticated with API keys (see docs/api.md). Unknown /v1 paths answer with a JSON 404.
  namespace :v1 do
    get "results", to: "results#show"
    match "*path", to: "errors#not_found", via: :all
  end

  # Swagger UI over docs/openapi.yaml (ADR 0042, docs/api-docs.md).
  get "docs", to: "api_docs#show", as: :api_docs
  get "docs/openapi.yaml", to: "api_docs#openapi", as: :api_docs_openapi, format: false

  get "about" => "home#about"
  root "home#index"
end
