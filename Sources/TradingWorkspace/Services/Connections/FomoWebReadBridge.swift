import Foundation

/// Read through Fomo's own signed-in page. Account credentials stay in WebKit.
enum FomoWebReadBridge {
  enum Slot: String {
    case portfolio = "__trigPortfolioRead"
    case theses = "__trigThesesRead"

    func cancelSource(_ id: UUID) -> String {
      "if (window.\(rawValue)?.id === '\(id.uuidString)') window.\(rawValue).controller.abort();"
    }
  }

  static let prelude = #"""
    if (location.origin !== "https://fomo.family") return {state: "anonymous"};
    const resources = performance.getEntriesByType("resource").map(item => item.name);
    function moduleURL(prefix) {
      return resources.find(value => {
        const url = new URL(value);
        return url.origin === location.origin &&
          new RegExp("^/assets/" + prefix + "-v2-[A-Za-z0-9_-]+\\.js$").test(url.pathname);
      });
    }
    const stateURLs = [moduleURL("sha3"), moduleURL("client")].filter(Boolean);
    let identity;
    let identityStore;
    for (const source of stateURLs) {
      const module = await import(source);
      for (const exported of Object.values(module)) {
        if (typeof exported?.getState !== "function") continue;
        const state = exported.getState();
        const candidate = state?.snapshot ?? state?.session;
        if (candidate?.status === "authenticated" && (candidate.fomoUserId || candidate.privyDid)) {
          identity = candidate; identityStore = exported; break;
        }
      }
      if (identity) break;
    }
    if (!identity) return {state: "anonymous"};
    let id = identity.fomoUserId;
    if (identity.wallets?.solana?.address !== expectedWallet) return {state: "accountChanged"};
    const sessionIdentity = identity.fomoUserId ?? identity.privyDid;
    const isFrame = Boolean(id);
    if (!isFrame) {
      const cacheURL = moduleURL("queryClient");
      if (!cacheURL) return {state: "loading"};
      const cacheModule = await import(cacheURL);
      const cache = Object.values(cacheModule).find(value => typeof value?.getQueryData === "function");
      const account = cache?.getQueryData(["account", "v3", identity.privyDid]);
      if (!account) return {state: "loading"};
      if (account.address !== expectedWallet) return {state: "accountChanged"};
      id = account.id;
    }
    if (typeof id !== "string" || !/^[0-9a-f-]{36}$/i.test(id)) return {state: "unavailable"};
    const fetchURL = moduleURL(isFrame ? "frameFetch" : "fomoFetch");
    if (!fetchURL) return {state: "loading"};
    const api = await import(fetchURL);
    if (typeof api.f !== "function") return {state: "readerChanged"};

    const previous = window[readSlot];
    previous?.controller?.abort();
    const controllerState = {id: readID, controller: new AbortController()};
    window[readSlot] = controllerState;
    async function get(path, chainHeader) {
      controllerState.controller.signal.throwIfAborted();
      const controller = new AbortController(), timer = setTimeout(() => controller.abort(), 25000);
      const cancel = () => controller.abort();
      controllerState.controller.signal.addEventListener("abort", cancel, {once:true});
      try {
        const result = await api.f(path, {
          method: "GET", headers: {"X-Supported-Chains": chainHeader}, signal: controller.signal
        });
        if (isFrame && !result?.ok) throw {status: result?.status};
        const body = isFrame ? await result.json() : result;
        if (body?.success !== true || body.statusCode !== 200) throw {status: body?.statusCode};
        return body.responseObject;
      } catch (error) {
        controllerState.controller.signal.throwIfAborted();
        if (controller.signal.aborted) throw {state: "timeout"};
        if (error instanceof SyntaxError) throw {state: "invalidResponse"};
        const status = error?.status ?? error?.statusCode;
        if (Number.isInteger(status) && status >= 400 && status <= 599)
          throw {state: "apiError", status};
        throw {state: "requestFailed"};
      } finally { clearTimeout(timer); controllerState.controller.signal.removeEventListener("abort", cancel); }
    }
    function accountForRead() {
      const state = identityStore.getState(), latest = state?.snapshot ?? state?.session;
      return latest?.status === "authenticated" &&
        (latest.fomoUserId ?? latest.privyDid) === sessionIdentity && latest.wallets?.solana?.address === expectedWallet
        ? latest : null;
    }

    """#
}
