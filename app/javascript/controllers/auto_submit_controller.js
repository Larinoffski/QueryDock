import { Controller } from "@hotwired/stimulus"

// Submits the form when a field changes (the organization switcher).
export default class extends Controller {
  submit() {
    this.element.requestSubmit()
  }
}
