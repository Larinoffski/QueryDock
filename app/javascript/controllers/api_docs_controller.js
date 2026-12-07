import { Controller } from "@hotwired/stimulus"

// Renders Swagger UI for the OpenAPI document at urlValue. The bundle (about 1.6 MB) is imported
// on connect, so only the docs page downloads it.
export default class extends Controller {
  static values = { url: String }

  async connect() {
    const { default: SwaggerUIBundle } = await import("swagger-ui-dist/swagger-ui-bundle.js")
    SwaggerUIBundle({ url: this.urlValue, domNode: this.element, deepLinking: true })
  }

  disconnect() {
    this.element.replaceChildren()
  }
}
