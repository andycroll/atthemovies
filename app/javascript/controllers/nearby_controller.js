import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["status", "within"]
  static values = { url: { type: String, default: "/cinemas" } }

  find() {
    if (!navigator.geolocation) {
      this.statusTarget.textContent = "Your browser does not support location."
      return
    }
    this.statusTarget.textContent = "Finding your location…"
    navigator.geolocation.getCurrentPosition(
      ({ coords }) => {
        const url = new URL(this.urlValue, window.location.origin)
        url.searchParams.set("near", `${coords.latitude.toFixed(3)},${coords.longitude.toFixed(3)}`)
        if (this.hasWithinTarget) url.searchParams.set("within", this.withinTarget.value)
        window.location.href = url
      },
      () => { this.statusTarget.textContent = "Location unavailable. Check your browser allows this site to use it." },
      { timeout: 10000, maximumAge: 300000 }
    )
  }
}
