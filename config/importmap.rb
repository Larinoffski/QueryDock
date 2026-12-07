# Pin npm packages by running ./bin/importmap

pin "application"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin_all_from "app/javascript/controllers", under: "controllers"
# Imported on demand by the api_docs controller only, so it is not preloaded on every page.
pin "swagger-ui-dist/swagger-ui-bundle.js", to: "swagger-ui-dist--swagger-ui-bundle.js.js", preload: false # @5.36.0
