import { Controller } from "@hotwired/stimulus"

// Opens and closes a native <dialog> (modal). Closing empties the Turbo Frame inside it, so a
// reveal-once secret never stays in the page.
export default class extends Controller {
  static targets = ["dialog", "frame"]

  open() {
    if (!this.dialogTarget.open) this.dialogTarget.showModal()
  }

  close() {
    this.dialogTarget.close()
  }

  // A click on the backdrop (the dialog element itself, outside its content box) closes the dialog.
  backdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }

  // Before Turbo caches the page: close the dialog and drop what is in it (a revealed key).
  clear() {
    if (this.dialogTarget.open) this.dialogTarget.close()
    this.reset()
  }

  reset() {
    if (!this.hasFrameTarget) return
    this.frameTarget.removeAttribute("src")
    this.frameTarget.innerHTML = ""
  }
}
