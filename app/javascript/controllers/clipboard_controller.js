import { Controller } from "@hotwired/stimulus"

// Copies the text of the source target to the clipboard and shows a success state on the button.
// Falls back to a selected textarea where the async Clipboard API is not available.
export default class extends Controller {
  static targets = ["source", "button", "label"]
  static values = { copied: String, reset: { type: Number, default: 2000 } }

  async copy() {
    const text = this.sourceTarget.value ?? this.sourceTarget.textContent
    const copied = await this.write(text.trim())
    if (copied) this.showCopied()
  }

  async write(text) {
    try {
      await navigator.clipboard.writeText(text)
      return true
    } catch {
      return this.legacyCopy(text)
    }
  }

  legacyCopy(text) {
    const area = document.createElement("textarea")
    area.value = text
    area.setAttribute("readonly", "")
    area.className = "fixed top-0 left-0 opacity-0"
    this.element.appendChild(area)
    area.select()
    const ok = document.execCommand("copy")
    area.remove()
    return ok
  }

  showCopied() {
    if (!this.hasLabelTarget) return
    this.original ??= this.labelTarget.textContent
    this.labelTarget.textContent = this.copiedValue
    this.element.dataset.copied = "true"
    clearTimeout(this.timer)
    this.timer = setTimeout(() => {
      this.labelTarget.textContent = this.original
      delete this.element.dataset.copied
    }, this.resetValue)
  }

  disconnect() {
    clearTimeout(this.timer)
  }
}
