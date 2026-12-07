export function useLocalWindow(window: EventTarget, callback: EventListener): () => void {
  window.addEventListener("change", callback, true);
  return () => window.removeEventListener("change", callback, false);
}
