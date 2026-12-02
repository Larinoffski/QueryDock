import { Controller } from "@hotwired/stimulus"

// A toast that removes itself after a delay (or when dismissed).
export default class extends Controller {
  static values = { delay: { type: Number, default: 6000 } }

  connect() {
    this.timer = setTimeout(() => this.dismiss(), this.delayValue)
  }

  dismiss() {
    this.element.remove()
  }

  disconnect() {
    clearTimeout(this.timer)
  }
}
