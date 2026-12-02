import { Controller } from "@hotwired/stimulus"

// Moves the server-rendered toasts (waiting in <template> elements) into the empty live region,
// so assistive technology announces them as they appear.
export default class extends Controller {
  static targets = ["region", "template"]

  templateTargetConnected(template) {
    this.regionTarget.appendChild(template.content.cloneNode(true))
    template.remove()
  }
}
