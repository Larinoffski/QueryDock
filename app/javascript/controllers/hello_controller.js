import { Controller } from "@hotwired/stimulus"

// Proves the importmap + Stimulus pipeline: toggles the greeting text.
// The texts come from the view (translated), as data attributes.
export default class extends Controller {
  static targets = ["output"]
  static values = { hello: String, goodbye: String }

  connect() {
    this.outputTarget.textContent = this.helloValue
  }

  toggle() {
    const hello = this.outputTarget.textContent === this.helloValue
    this.outputTarget.textContent = hello ? this.goodbyeValue : this.helloValue
  }
}
