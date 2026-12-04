enum FomoThesisBridge {
  static let read = FomoWebReadBridge.prelude + #"""
    const networkId = "1399811149";
    const query = new URLSearchParams({tokenAddress: mint, networkId});
    if (lastID) query.set("lastId", lastID);
    let feed;
    try { feed = await get("/feed/token/thesis?" + query, networkId); }
    catch (failure) { controllerState.controller.signal.throwIfAborted(); return failure; }
    if (!Array.isArray(feed?.items)) return {state: "invalidResponse"};
    if (!accountForRead()) return {state: "accountChanged"};

    function number(value) {
      if (typeof value === "string" && value.trim()) value = Number(value);
      return Number.isFinite(value) ? value : null;
    }
    function positionStats(trade) {
      if (!trade || typeof trade !== "object") return;
      const stats = {
        value: number(trade.usdValue), holding: number(trade.humanTokenAmount),
        unrealized: number(trade.unrealizedPnlUsd), realized: number(trade.realizedPnlUsd),
        unrealizedPercent: number(trade.percentageUnrealizedPnl),
        realizedPercent: number(trade.percentageRealizedPnl)
      };
      if (trade.closedAt || Object.values(stats).some(value => value !== null))
        return {closed: Boolean(trade.closedAt), ...stats};
    }

    const seen = new Set();
    const posts = feed.items.flatMap(row => {
      if (!row || typeof row !== "object") return [];
      const comment = row.comment ?? row.thesis ?? row;
      const id = comment.id ?? row.commentId;
      const text = comment.comment;
      const tokenAddress = row.authorTrade?.tokenAddress ?? row.tokenAddress;
      const tokenNetwork = row.authorTrade?.networkId ?? row.networkId;
      if ((typeof tokenAddress === "string" && tokenAddress !== mint) ||
          (tokenNetwork != null && String(tokenNetwork) !== networkId) ||
          typeof id !== "string" || !id.length || id.length > 128 || seen.has(id) ||
          typeof text !== "string" || !text.trim()) return [];
      seen.add(id);
      const author = [row.userHandle, comment.userHandle, row.author?.userHandle, comment.user?.userHandle]
        .find(value => typeof value === "string" && value.trim()) ?? "Fomo trader";
      const rawDate = comment.createdAt ?? row.createdAt;
      const date = typeof rawDate === "number" && rawDate > 0
        ? new Date(rawDate < 1e12 ? rawDate * 1000 : rawDate)
        : typeof rawDate === "string" && rawDate.length < 64 ? new Date(rawDate) : null;
      return [{id, author: author.trim().slice(0, 80), text: text.trim().slice(0, 3000),
        timestamp: date && Number.isFinite(date.getTime()) ? date.toISOString() : null,
        position: positionStats(row.authorTrade)}];
    });
    const rawID = feed.hasNextPage === true ? feed.items.at(-1)?.id : null;
    const cursor = typeof rawID === "string" ? rawID : Number.isSafeInteger(rawID) ? String(rawID) : "";
    const nextID = cursor && cursor.length <= 256 && cursor !== lastID ? cursor : null;
    if (feed.items.length && !posts.length && !nextID) return {state: "invalidResponse"};
    return JSON.stringify({posts, nextID});
    """#
}
