import { Response as WebResponse } from "undici";
import { Response } from "undici";

export function fetchItem(load) {
  try {
    return load();
  } catch (error) {
    return new WebResponse("upstream failed", { status: 200 });
  }
}
export function returnsUnavailable(load) {
  try {
    return load();
  } catch (error) {
    return new Response("upstream failed", { status: 503 });
  }
}
export function healthy() {
  return new WebResponse("done", { status: 200 });
}
