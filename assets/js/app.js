// Project Red client entry point
import "phoenix_html"
import { Socket } from "phoenix"
import { LiveSocket } from "phoenix_live_view"
import { hooks as colocatedHooks } from "phoenix-colocated/red"
import topbar from "../vendor/topbar"

import { SupportHook, AuthenticationHook, RegistrationHook } from "webauthn_components"
import { HardwarePreviewHook } from "./hardware_preview_hook"

// --- Theme management (light / dark / system) ---
const applyTheme = (theme) => {
  if (theme === "light" || theme === "dark") {
    localStorage.setItem("phx:theme", theme)
    document.documentElement.setAttribute("data-theme", theme)
  } else {
    localStorage.removeItem("phx:theme")
    document.documentElement.removeAttribute("data-theme")
  }
}

applyTheme(localStorage.getItem("phx:theme") || "system")

window.addEventListener("storage", (e) => {
  if (e.key === "phx:theme") applyTheme(e.newValue || "system")
})

window.addEventListener("phx:set-theme", (e) => {
  const target = e.target?.closest?.("[data-phx-theme]") || e.target
  const theme = target?.dataset?.phxTheme || e.detail?.theme || "system"
  applyTheme(theme)
})

// --- Safe PWA service worker registration (static assets + offline fallback only) ---
if ("serviceWorker" in navigator) {
  window.addEventListener("load", () => {
    navigator.serviceWorker.register("/sw.js").catch(() => {
      // Service worker registration is optional; fail silently on restricted browsers.
    })
  })
}

let deferredInstallPrompt = null
window.addEventListener("beforeinstallprompt", (e) => {
  e.preventDefault()
  deferredInstallPrompt = e
  window.dispatchEvent(new CustomEvent("red:install-available"))
})

window.addEventListener("red:trigger-install", async () => {
  if (!deferredInstallPrompt) return
  deferredInstallPrompt.prompt()
  await deferredInstallPrompt.userChoice
  deferredInstallPrompt = null
})

// --- LiveView Hooks ---
const customHooks = {
  Highlight: {
    mounted() {
      const code = this.el.querySelector("code")
      if (code && window.hljs) window.hljs.highlightElement(code)
    },
    updated() {
      const code = this.el.querySelector("code")
      if (code && window.hljs) window.hljs.highlightElement(code)
    }
  },
  SupportHook,
  AuthenticationHook,
  RegistrationHook,
  HardwarePreview: HardwarePreviewHook,
  SmartScroll: {
    mounted() {
      this.el.scrollTop = this.el.scrollHeight
      this.el.dataset.atBottom = "true"
      this.el.addEventListener("scroll", () => {
        const atBottom = this.el.scrollHeight - this.el.scrollTop <= this.el.clientHeight + 100
        this.el.dataset.atBottom = String(atBottom)
      })
    },
    updated() {
      if (this.el.dataset.atBottom === "true") {
        this.el.scrollTo({ top: this.el.scrollHeight, behavior: "smooth" })
      }
    }
  },
  CopyText: {
    mounted() {
      this.el.addEventListener("click", () => {
        const text = this.el.dataset.copy
        if (text && navigator.clipboard) {
          navigator.clipboard.writeText(text).then(() => {
            const orig = this.el.textContent
            this.el.textContent = "Copied"
            setTimeout(() => { this.el.textContent = orig }, 1500)
          })
        }
      })
    }
  }
}

const csrfToken = document.querySelector("meta[name='csrf-token']")?.getAttribute("content")
const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: { _csrf_token: csrfToken },
  hooks: { ...colocatedHooks, ...customHooks }
})

topbar.config({ barColors: { 0: "#dc2626" }, shadowColor: "rgba(0, 0, 0, .15)" })
window.addEventListener("phx:page-loading-start", () => topbar.show(300))
window.addEventListener("phx:page-loading-stop", () => topbar.hide())

liveSocket.connect()
window.liveSocket = liveSocket

// Progressive Web App install prompt & notification permission helpers
let deferredInstallPrompt = null
window.addEventListener("beforeinstallprompt", (event) => {
  event.preventDefault()
  deferredInstallPrompt = event
  window.dispatchEvent(new CustomEvent("red:pwa-installable"))
})

window.addEventListener("red:install-pwa", async () => {
  if (!deferredInstallPrompt) return
  deferredInstallPrompt.prompt()
  await deferredInstallPrompt.userChoice
  deferredInstallPrompt = null
})

window.addEventListener("red:request-notifications", async () => {
  if (typeof Notification === "undefined") return
  await Notification.requestPermission()
})

if (process.env.NODE_ENV === "development") {
  window.addEventListener("phx:live_reload:attached", ({ detail: reloader }) => {
    reloader.enableServerLogs()
    let keyDown
    window.addEventListener("keydown", (e) => (keyDown = e.key))
    window.addEventListener("keyup", () => (keyDown = null))
    window.addEventListener(
      "click",
      (e) => {
        if (keyDown === "c") {
          e.preventDefault()
          e.stopImmediatePropagation()
          reloader.openEditorAtCaller(e.target)
        } else if (keyDown === "d") {
          e.preventDefault()
          e.stopImmediatePropagation()
          reloader.openEditorAtDef(e.target)
        }
      },
      true
    )
    window.liveReloader = reloader
  })
}
