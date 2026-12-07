export function wrongCapture(handler: EventListener): () => void {
  window.addEventListener('keydown', handler, false);
  return () => window.removeEventListener("keydown", handler, true);
}

export function sameCapture(listener: EventListener): () => void {
  window.addEventListener("keydown", listener, false);
  return () => window.removeEventListener("keydown", listener, false);
}

export function lifecycleChanged(handler: EventListener, other: EventListener): () => void {
  window.addEventListener("keydown", handler, true);
  return () => window.removeEventListener("keyup", other, false);
}
