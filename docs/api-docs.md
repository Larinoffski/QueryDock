# API reference page

`/docs` shows the Search API in Swagger UI, rendered from [openapi.yaml](openapi.yaml). Decision and alternatives: [ADR 0042](adr/0042-swagger-ui-from-vendored-swagger-ui-dist-without-a-gem.md).

## Using it

- Open http://localhost:3100/docs (no sign-in needed). The raw document is at http://localhost:3100/docs/openapi.yaml.
- To call the API from the page, click **Authorize**, paste an API key (see [api.md](api.md#getting-a-key)), then **Try it out** on `GET /v1/results`. Calls count against the organization's rate limits and quota like any other API call.
- `servers` in `docs/openapi.yaml` lists the local stack only, so calls go to `http://localhost:3100`.

## How it works

| Part | File |
|---|---|
| Routes `api_docs` (`/docs`) and `api_docs_openapi` (`/docs/openapi.yaml`) | `config/routes.rb` |
| Controller: renders the page, sends `docs/openapi.yaml` as `application/yaml` | `app/controllers/api_docs_controller.rb` |
| Page: title, link to the document, mount point, stylesheet, `turbo-visit-control: reload` | `app/views/api_docs/show.html.erb`, `config/locales/api_docs.{en,es}.yml` |
| Stimulus controller `api-docs`: imports the bundle on connect and starts Swagger UI on the document URL | `app/javascript/controllers/api_docs_controller.js` |
| Swagger UI bundle, pinned with `preload: false` | `config/importmap.rb`, `vendor/javascript/swagger-ui-dist--swagger-ui-bundle.js.js` |
| Swagger UI stylesheet, same package version | `vendor/assets/stylesheets/swagger-ui.css` |
| Tests | `test/controllers/api_docs_controller_test.rb`, `test/system/api_docs_test.rb` |

- **One document.** The page reads the same `docs/openapi.yaml` that `test/integration/v1/openapi_test.rb` validates real responses against, so the page cannot show a contract the API does not keep.
- **CSP.** Everything is served from the app's own origin and no inline script is needed, so `config/initializers/content_security_policy.rb` is unchanged. The system test runs with the policy enforced.
- **Only on this page.** The bundle is loaded by a dynamic `import()` in the Stimulus controller and is not preloaded, so other pages do not download it.
- **Bundle export.** The jspm build exports the Swagger UI function as the default export; the named `SwaggerUIBundle` export is empty, so the controller uses `default`.

## Updating Swagger UI

Both files must come from the same `swagger-ui-dist` version.

1. Check for a newer version: `docker compose exec app bin/importmap outdated`.
2. Pin the new bundle (replace `X.Y.Z`): `docker compose exec app bin/importmap pin swagger-ui-dist@X.Y.Z/swagger-ui-bundle.js`, then keep `preload: false` on the pin in `config/importmap.rb`.
3. Replace `vendor/assets/stylesheets/swagger-ui.css` with `package/swagger-ui.css` from `https://registry.npmjs.org/swagger-ui-dist/-/swagger-ui-dist-X.Y.Z.tgz` (check the tarball against `dist.integrity` from `https://registry.npmjs.org/swagger-ui-dist/X.Y.Z`) and update the version in its first-line comment.
4. Run `make test`: `test/system/api_docs_test.rb` fails if the new bundle does not render under the CSP.
