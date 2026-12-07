export function incorrect(handler) {
  window.addEventListener("resize", handler, true);
  return () => window.removeEventListener("resize", handler, false);
}

export function correct(handler) {
  window.addEventListener("resize", handler, true);
  return () => window.removeEventListener("resize", handler, true);
}

export function dynamic(handler, capture) {
  window.addEventListener("resize", handler, capture);
  return () => window.removeEventListener("resize", handler, false);
}

export function managed(handler, controller) {
  window.addEventListener("resize", handler, { signal: controller.signal });
  return () => controller.abort();
}
