import { Controller } from "@hotwired/stimulus"

// Shows and hides a panel (user menu, mobile navigation, raw JSON). Keeps aria-expanded on the
// button in sync; clicking outside or pressing Escape closes it when `closeOutside` is true.
export default class extends Controller {
  static targets = ["button", "panel"]
  static values = { open: { type: Boolean, default: false }, closeOutside: { type: Boolean, default: true } }

  connect() {
    this.render()
  }

  toggle() {
    this.openValue = !this.openValue
  }

  hide(event) {
    if (!this.openValue || !this.closeOutsideValue) return
    if (event.type === "click" && this.element.contains(event.target)) return
    this.openValue = false
  }

  openValueChanged() {
    this.render()
  }

  render() {
    if (!this.hasPanelTarget) return
    this.panelTarget.hidden = !this.openValue
    if (this.hasButtonTarget) this.buttonTarget.setAttribute("aria-expanded", String(this.openValue))
  }
}
