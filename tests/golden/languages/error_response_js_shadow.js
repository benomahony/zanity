import { Response as WebResponse } from "undici";
export function handles(load, WebResponse) {
  try {
    return load();
  } catch (failure) {
    return new WebResponse("custom protocol", { status: 200 });
  }
}
