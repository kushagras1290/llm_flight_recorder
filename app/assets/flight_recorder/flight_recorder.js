// Reloads the replay while it waits or runs. The element with data-poll is gone
// once the replay has finished, which ends the polling.
const POLL_INTERVAL_MS = 2000

// Ordinary links and downloads need no Turbo, and its progress bar would break
// the style policy. Only the replay frame uses it.
window.Turbo.config.drive.enabled = false

setInterval(() => {
  const marker = document.querySelector("turbo-frame [data-poll]")
  if (!marker || document.hidden) return

  const frame = marker.closest("turbo-frame")
  if (frame.src) {
    frame.reload()
  } else {
    frame.src = marker.dataset.poll
  }
}, POLL_INTERVAL_MS)
