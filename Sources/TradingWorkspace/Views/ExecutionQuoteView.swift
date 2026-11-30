import SwiftUI

struct ExecutionQuoteView: View {
  private enum TokenSide: Identifiable {
    case pay, receive
    var id: Self { self }
  }

  @Environment(\.dismiss) private var dismiss
  @Environment(WalletStore.self) private var walletStore: WalletStore?
  @Environment(PortfolioStore.self) private var portfolio: PortfolioStore?
  @State private var fetchedQuote: ExecutionQuote?
  @State private var plan: MarketTradePlan?
  @State private var submitted: WalletTradeActivity?
  @State private var refreshing = false
  @State private var confirming = false
  @State private var error: String?
  @State private var providerStore = ExecutionProviderStore()
  @State private var provider = "auto"
  @State private var quoteSide = "buy"
  @State private var orderType = ExecutionOrderType.market
  @State private var fromChain: String
  @State private var toChain: String
  @State private var fromToken: Asset?
  @State private var toToken: Asset?
  @State private var amount = ""
  @State private var price = ""
  @State private var slippage = SlippagePreset.standard
  @State private var sender = ""
  @State private var recipient = ""
  @State private var recipientDraft = ""
  @State private var fundingWalletID: UUID?
  @State private var fundFromWallet = true
  @State private var pickingToken: TokenSide?
  @State private var showSettings = false
  @State private var showRecipient = false
  @State private var showRoute = false

  init(marketAsset: Asset, initialChain: String, initialFundingWalletID: UUID?) {
    let asset = marketAsset.chainID == initialChain ? marketAsset : initialChain == "solana" ? .solana : nil
    _fromChain = State(initialValue: initialChain)
    _toChain = State(initialValue: initialChain)
    _fromToken = State(initialValue: asset?.settlementAsset)
    _toToken = State(initialValue: asset)
    _fundingWalletID = State(initialValue: initialFundingWalletID)
  }

  private var selectedProvider: ExecutionProvider? { ExecutionProvider(rawValue: provider) }
  private var selectedInfo: ExecutionProviderInfo? {
    providerStore.providers.first { $0.id == selectedProvider }
  }
  private var availableOrderTypes: [ExecutionOrderType] {
    selectedInfo?.orderTypes ?? ExecutionOrderType.allCases
  }
  private var isBridge: Bool { fromChain != toChain }
  private var busy: Bool { refreshing || confirming || walletStore?.submitting == true }
  private var walletQuote: ExecutionQuote? {
    guard let fetchedQuote, fetchedQuote.matches(request) else { return nil }
    return fetchedQuote
  }
  private var activity: WalletTradeActivity? {
    guard let submitted else { return nil }
    return walletStore?.trades.entries.first { $0.id == submitted.id } ?? submitted
  }
  private var supportsWalletRoute: Bool {
    orderType == .market
      && (selectedProvider?.usesMarketTrade ?? true)
      && (fromChain.hasPrefix("eip155:") || (fromChain == "solana" && isBridge))
      && (toChain == "solana" || toChain.hasPrefix("eip155:"))
  }
  private var fundingFamily: WalletFamily { fromChain == "solana" ? .solana : .evm }
  private var funding: (wallet: TradingWallet, account: WalletAccount)? {
    guard supportsWalletRoute, fundFromWallet else { return nil }
    return walletStore?.funding(walletID: fundingWalletID, family: fundingFamily)
  }
  private var walletRecipient: WalletAccount? {
    let family: WalletFamily = toChain == "solana" ? .solana : .evm
    return funding?.wallet.accounts.first { $0.family == family }
  }
  private var balance: String? {
    guard let fromToken, let funding else { return nil }
    return portfolio?.walletBalance(chain: fromChain, mint: fromToken.id, account: funding.account)
  }
  private var maxAmount: String? {
    guard let balance, QuoteAmount.isPositive(balance), let fromToken else { return nil }
    // Native gas assets must leave room for origin fees.
    let native = chains.first { $0.id == fromChain }?.nativeToken?.address
    guard fromToken.id != native, fromToken.id != Asset.solana.id,
      fromToken.id != "0x0000000000000000000000000000000000000000" else { return nil }
    return balance
  }
  private var needsRecipient: Bool {
    (funding != nil && request.context.recipient.map { Asset.validAddress($0, chain: toChain) } != true)
      || (isBridge && selectedInfo?.recipientRequiredCrossChain == true && request.context.recipient == nil)
  }
  private var request: ExecutionQuoteRequest {
    ExecutionQuoteRequest(
      provider: selectedProvider,
      side: orderType == .stopLoss ? "sell" : quoteSide,
      input: ExecutionTokenRef(chain: fromChain, address: fromToken?.id ?? ""),
      output: ExecutionTokenRef(chain: toChain, address: toToken?.id ?? ""),
      amount: amount.trimmingCharacters(in: .whitespacesAndNewlines), orderType: orderType,
      slippageBps: slippage.basisPoints,
      limitPriceUsd: orderType == .limit ? price : nil,
      triggerPriceUsd: orderType == .stopLoss ? price : nil,
      context: ExecutionQuoteContext(
        sender: funding?.account.address ?? (sender.isEmpty ? nil : sender),
        recipient: recipient.isEmpty ? walletRecipient?.address : recipient))
  }
  private var quotableRequest: ExecutionQuoteRequest? {
    if request.isValid, !needsRecipient, selectedInfo?.configured != false { return request }
    return nil
  }
  private var chains: [ExecutionChain] {
    let infos = selectedInfo.map { [$0] } ?? providerStore.providers
    var unique: [String: ExecutionChain] = [:]
    for chain in infos.flatMap(\.chains) where chain.enabled {
      unique[chain.id] = chain
    }
    return unique.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
  private var nativeTokens: [Asset] {
    chains.compactMap { chain in
      guard let native = chain.nativeToken else { return nil }
      return Asset(id: native.address, name: native.symbol, symbol: native.symbol, network: chain.name,
        pool: "", decimals: native.decimals, priceUsd: nil, chainId: chain.id)
    }
  }

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { clock in
      let quote = walletQuote
      VStack(spacing: 0) {
        header.padding(.horizontal, 20).padding(.vertical, 13)
          .background { WorkspaceChrome(region: .toolbar) }
        Divider()
        ScrollView {
          VStack(spacing: 10) {
            if let activity {
              submittedTrade(activity)
            } else {
              amountCards(quote, at: clock.date)
              if orderType != .market { conditionalFields }
              if orderType == .market { recipientRow }
              routeDetails(quote, at: clock.date)
            }
          }
          .padding(.horizontal, 20).padding(.vertical, 14)
          .disabled(busy)
        }
        .scrollBounceBehavior(.basedOnSize)
        VStack(spacing: 8) {
          if let error = error ?? providerStore.error {
            ConfirmationNote(text: error, warning: true)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          footer(quote, at: clock.date)
        }
          .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 18)
      }
    }
    .frame(width: 456, height: activity != nil ? 332 : plan == nil ? 522 : 594)
    .background(TerminalStyle.canvas)
    .preferredColorScheme(.dark)
    .font(AppTypography.body)
    .interactiveDismissDisabled(busy)
    .task { await providerStore.load() }
    .task(id: submitted?.id) {
      if submitted?.status == .pending { await walletStore?.refreshActivity() }
    }
    .onChange(of: request) { _, _ in
      fetchedQuote = nil
      plan = nil
      error = nil
    }
    .onChange(of: availableOrderTypes) { _, values in
      if !values.contains(orderType) { orderType = values.first ?? .market }
    }
    .onChange(of: provider) { _, _ in
      let available = chains.map(\.id)
      if let first = available.first {
        if !available.contains(fromChain) { changeToken(nil, chain: first, side: .pay) }
        if !available.contains(toChain) { changeToken(nil, chain: first, side: .receive) }
      }
    }
    .onChange(of: orderType) { _, value in
      price = ""
      if value == .stopLoss { quoteSide = "sell" }
      if value != .market { provider = ExecutionProvider.flash.rawValue }
    }
    .onChange(of: quoteSide) { _, _ in reversePair() }
    .sheet(item: $pickingToken) { side in
      AssetSearchView(workspace: WorkspaceStore.shared,
        initialChain: side == .pay ? fromChain : toChain, nativeTokens: nativeTokens,
        onSelect: { token in changeToken(token, chain: token.chainID, side: side) })
    }
  }

  private var header: some View {
    HStack(spacing: 9) {
      ConfirmationHeading(title: reviewTitle, subtitle: "",
        icon: plan?.review.approve == true && activity == nil ? "checkmark.shield" : "arrow.left.arrow.right")
      if activity == nil {
        Button {
          showSettings.toggle()
        } label: {
          Image(systemName: "gearshape").font(.system(size: 15, weight: .medium))
            .frame(width: 32, height: 32)
        }
        .buttonStyle(TerminalControlStyle(glass: .init(cornerRadius: 11)))
        .accessibilityLabel("Swap settings").help("Swap settings")
        .popover(isPresented: $showSettings, arrowEdge: .bottom) { settings }
      }
      Button { dismiss() } label: {
        Image(systemName: "xmark").font(.system(size: 14, weight: .medium))
          .frame(width: 32, height: 32)
      }
      .buttonStyle(TerminalControlStyle(glass: .init(cornerRadius: 11)))
      .keyboardShortcut(.cancelAction)
      .accessibilityLabel("Close swap").help("Close swap")
    }
    .disabled(busy)
  }

  private var reviewTitle: String {
    if let activity { return activity.isBridge ? "Bridge status" : "Swap activity" }
    if let plan, plan.review.expiry > .now {
      if plan.review.approve { return "Review token approval" }
      return isBridge ? "Review bridge" : "Review swap"
    }
    return "Swap"
  }

  private func amountCards(_ quote: ExecutionQuote?, at date: Date) -> some View {
    let receive = plan?.review.approve == false ? plan?.review.receive : quote?.receiveAmount
    return VStack(spacing: 14) {
      WalletSwapCard(title: "You pay", token: fromToken, network: networkName(fromChain),
        onSelectToken: { pickingToken = .pay }, onMax: maxAmount.map { limit in { amount = limit } }
      ) {
        TextField("0.00", text: $amount).textFieldStyle(.plain).accessibilityLabel("Amount to spend")
      } detail: {
        if let balance, let fromToken { Text("\(balance) \(fromToken.symbol) available") }
      }
      WalletSwapCard(title: "You receive", token: toToken, network: networkName(toChain),
        onSelectToken: { pickingToken = .receive }
      ) {
        Text(PortfolioFormat.quantity(receive))
          .lineLimit(1).minimumScaleFactor(0.55)
          .foregroundStyle(quote == nil ? .secondary : .primary)
          .accessibilityLabel("Estimated amount received")
          .accessibilityValue(receive ?? "Unavailable")
          .help(receive.map { "\($0) \(toToken?.symbol ?? "")" } ?? "Refresh to get a quote")
      } detail: {
        if refreshing {
          ProgressView().controlSize(.mini).accessibilityLabel("Getting quote")
        } else if let expiry = plan?.review.expiry
          ?? quote.map({ Date(timeIntervalSince1970: $0.expiresAt) }), date >= expiry {
          Text("Quote expired").foregroundStyle(.orange)
        } else {
          Text("Estimated")
        }
      }
    }
    .overlay {
      Button(action: reversePair) {
        Image(systemName: "arrow.down").font(.system(size: 15, weight: .semibold))
          .foregroundStyle(.primary)
          .frame(width: 34, height: 34)
          .background(TerminalStyle.panel, in: RoundedRectangle(cornerRadius: 9))
          .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.16)) }
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .offset(y: 4)
      .accessibilityLabel("Reverse swap direction").help("Reverse swap direction")
      .disabled(orderType != .market)
    }
  }

  private var recipientRow: some View {
    HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 3) {
        Text("Recipient").font(AppTypography.calloutMedium)
        Text(recipientDescription).font(AppTypography.caption).foregroundStyle(.secondary)
          .lineLimit(1)
        if let review = plan?.review, !review.approve {
          Text(verbatim: review.recipient)
            .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
            .textSelection(.enabled).lineLimit(1).minimumScaleFactor(0.78)
        }
      }
      Spacer(minLength: 4)
      Button(recipient.isEmpty && walletRecipient == nil ? "Set address" : "Change") {
        recipientDraft = recipient
        showRecipient = true
      }
      .buttonStyle(.plain).foregroundStyle(.blue).font(AppTypography.calloutMedium)
      .accessibilityLabel("Change recipient")
      .popover(isPresented: $showRecipient, arrowEdge: .bottom) { recipientEditor }
    }
    .padding(.horizontal, 13).padding(.vertical, 9)
    .background(TerminalStyle.field, in: RoundedRectangle(cornerRadius: 10))
    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(TerminalStyle.border).allowsHitTesting(false) }
  }

  private var recipientDescription: String {
    if !recipient.isEmpty { return "\(recipient.prefix(6))…\(recipient.suffix(4)) · \(networkName(toChain))" }
    if let walletRecipient, let funding {
      return "\(funding.wallet.label) · \(networkName(toChain)) · \(walletRecipient.shortAddress)"
    }
    return "Destination address on \(networkName(toChain))"
  }

  private var recipientEditor: some View {
    let entered = recipientDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    return VStack(alignment: .leading, spacing: 10) {
      field("Recipient on \(networkName(toChain))", text: $recipientDraft,
        placeholder: walletRecipient?.address ?? "Enter a public address")
      HStack {
        if walletRecipient != nil || !recipient.isEmpty {
          Button(walletRecipient == nil ? "Clear address" : "Use wallet address") {
            recipient = ""
            showRecipient = false
          }
        }
        Spacer()
        Button("Apply") {
          recipient = entered
          showRecipient = false
        }.keyboardShortcut(.defaultAction)
          .disabled(entered.isEmpty || !Asset.validAddress(entered, chain: toChain))
      }
    }
    .font(AppTypography.callout)
    .padding(14).frame(width: 360)
  }

  private var settings: some View {
    VStack(alignment: .leading, spacing: 11) {
      Text("Swap settings").font(AppTypography.bodySemibold)
      Picker("Route", selection: $provider) {
        Text("Automatic").tag("auto")
        ForEach(ExecutionProvider.allCases) { value in
          let info = providerStore.providers.first { $0.id == value }
          Text(value.name + (info?.configured == false ? " · Not configured" : "")).tag(value.rawValue)
        }
      }
      Picker("Order type", selection: $orderType) {
        ForEach(availableOrderTypes) { Text($0.name).tag($0) }
      }
      Picker("Slippage", selection: $slippage) {
        ForEach(SlippagePreset.allCases) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented)
      if supportsWalletRoute, walletStore?.funding(walletID: nil, family: fundingFamily) != nil {
        Toggle("Fund from tRig wallet", isOn: $fundFromWallet).toggleStyle(.switch).controlSize(.small)
      }
      if funding != nil {
        WalletFundingPicker(family: fundingFamily, selection: $fundingWalletID)
      } else {
        field("Public sender address", text: $sender, placeholder: "Enter a public address")
        if orderType != .market {
          field("Public destination address", text: $recipient, placeholder: "Enter a public address")
        }
      }
      if let info = selectedInfo, !info.configured {
        Text("Access to \(info.name) is not configured on this Mac.")
          .font(AppTypography.caption).foregroundStyle(.orange)
      }
      Button("Refresh available routes") { Task { await providerStore.load() } }
        .disabled(providerStore.isLoading)
    }.padding(14).frame(width: 340)
  }

  private var conditionalFields: some View {
    VStack(alignment: .leading, spacing: 8) {
      if orderType == .limit {
        Picker("Limit direction", selection: $quoteSide) {
          Text("Buy").tag("buy")
          Text("Sell").tag("sell")
        }.pickerStyle(.segmented)
      }
      field(orderType == .limit
        ? (quoteSide == "buy" ? "USD limit price · receive token" : "USD limit price · token being sold")
        : "USD stop price · token being sold", text: $price, placeholder: "0.00")
      if isBridge {
        Text("Conditional quotes require both tokens on the same chain.")
          .font(AppTypography.caption).foregroundStyle(.orange)
      }
    }
  }

  private func routeDetails(_ quote: ExecutionQuote?, at date: Date) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Button { showRoute.toggle() } label: {
        HStack {
          Text("Route & fees").font(AppTypography.calloutMedium)
          Spacer()
          if let quote, !showRoute {
            Text(quote.providerName).font(AppTypography.caption).foregroundStyle(.secondary)
          }
          Image(systemName: showRoute ? "chevron.up" : "chevron.down")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
        }
        .frame(minHeight: 20).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityValue(showRoute ? "Expanded" : "Collapsed")
      if showRoute {
        if let quote {
          row("Route", quote.providerName)
          if let funding {
            row("Funding wallet", "\(funding.wallet.label) · \(funding.account.shortAddress)")
          }
          if plan == nil {
            row("Minimum receive",
              quote.minimumReceive.map { "\($0) \(quote.output.symbol)" } ?? "Not supplied")
          }
          if let impact = PortfolioFormat.percent(plan?.review.priceImpactPercent ?? quote.priceImpactPercent) {
            row("Price impact", impact)
          }
          ForEach(Array((plan?.review.fees ?? quote.fees).enumerated()), id: \.offset) { _, fee in
            row(fee.kind, fee.amountUsd.map { PortfolioFormat.currency($0) }
              ?? fee.amount.flatMap { value in fee.token.map { "\(value) \($0.symbol)" } }
              ?? fee.rateBps.map { DisplayFormat.number(Decimal($0) / 100, decimals: 2) + "%" }
              ?? "Not supplied")
          }
          if plan == nil && quote.isFresh(at: date) {
            Text("Updated \(max(0, Int(date.timeIntervalSince1970 - quote.fetchedAt)))s ago")
              .font(AppTypography.caption).foregroundStyle(.secondary)
          }
          if plan == nil {
            ForEach(quote.warnings, id: \.self) { warning in
              Text(warning).font(AppTypography.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
          }
        } else {
          Text("Fees appear when a quote is available.")
            .font(AppTypography.caption).foregroundStyle(.secondary)
        }
      }
    }
    .padding(.horizontal, 13).padding(.vertical, 9)
    .background(TerminalStyle.field, in: RoundedRectangle(cornerRadius: 10))
    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(TerminalStyle.border).allowsHitTesting(false) }
  }

  @ViewBuilder private func footer(_ quote: ExecutionQuote?, at date: Date) -> some View {
    if let activity {
      if [.relayApproval, .lifiApproval].contains(activity.details.provider), activity.status == .confirmed {
        primaryButton("Refresh quote") {
          submitted = nil
          refreshQuote()
        }
      } else {
        primaryButton("Close") { dismiss() }
      }
    } else if let plan, let quote, plan.review.expiry > date {
      VStack(alignment: .leading, spacing: 8) {
        quoteSummary(plan.review, quote: quote)
        primaryButton(confirming ? "Confirming…" : plan.review.approve ? "Approve token"
          : isBridge ? "Confirm bridge" : "Confirm swap") {
          confirm(plan, quote: quote)
        }
        .disabled(busy || funding == nil)
      }
    } else {
      VStack(spacing: 6) {
        if let quote, !quote.provider.usesMarketTrade || funding == nil {
          Text("Quote only for this route").font(AppTypography.caption).foregroundStyle(.secondary)
        }
        primaryButton(quoteButtonTitle, action: refreshQuote)
          .disabled(quotableRequest == nil || busy)
      }
    }
  }

  private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(AppTypography.bodySemibold)
        .frame(maxWidth: .infinity, minHeight: 44)
    }
    .buttonStyle(TerminalControlStyle.primary)
  }

  private var quoteButtonTitle: String {
    if refreshing { return "Refreshing quote…" }
    if confirming { return "Confirming…" }
    if fromToken == nil || toToken == nil { return "Select tokens" }
    if request.input == request.output { return "Select different tokens" }
    if request.amount.isEmpty { return "Enter amount" }
    if needsRecipient { return "Set recipient" }
    return "Refresh quote"
  }

  private func refreshQuote() {
    guard !busy, let candidate = quotableRequest else { return }
    let canExecute = funding != nil
    refreshing = true
    error = nil
    fetchedQuote = nil
    plan = nil
    Task {
      defer { refreshing = false }
      do {
        let quote = try await ExecutionQuoteClient().quote(candidate)
        guard candidate == quotableRequest else { return }
        guard quote.matches(candidate) else { throw WalletFailure("Refresh to get a matching quote.") }
        fetchedQuote = quote
        if canExecute && quote.provider.usesMarketTrade {
          let ready = try await MarketTradeClient().prepare(candidate, quote: quote)
          guard candidate == quotableRequest else { return }
          plan = ready
        }
      } catch { self.error = error.localizedDescription }
    }
  }

  private func confirm(_ plan: MarketTradePlan, quote: ExecutionQuote) {
    guard !busy, plan.review.expiry > .now, quote.matches(request), let funding, let walletStore else { return }
    confirming = true
    error = nil
    Task {
      defer { confirming = false }
      do {
        if !walletStore.isUnlocked { try await walletStore.unlock() }
        guard plan.review.expiry > .now, quote.matches(request),
          self.funding?.wallet.id == funding.wallet.id else {
          throw WalletFailure("Refresh the quote to confirm this trade.")
        }
        submitted = try await walletStore.executeMarketTrade(
          plan, quote: quote, wallet: funding.wallet, account: funding.account)
      } catch { self.error = error.localizedDescription }
    }
  }

  private func quoteSummary(_ review: MarketTradePlan.Review, quote: ExecutionQuote) -> some View {
    ConfirmationDetails {
      if review.approve {
        ConfirmationMetric("Approval amount", "\(review.amount) \(quote.input.symbol)")
        if let spender = review.approvalSpender {
          ConfirmationAddress("Spender", spender)
        }
      } else {
        if PortfolioFormat.decimal(review.amount) != PortfolioFormat.decimal(request.amount) {
          ConfirmationRow("You pay", "\(review.amount) \(quote.input.symbol)")
        }
        ConfirmationRow("Minimum receive", "\(review.minimumReceive) \(quote.output.symbol)")
      }
      ConfirmationRow("Estimated origin gas", "\(review.fee) \(review.feeSymbol)")
    }
    .font(AppTypography.callout)
  }

  private func submittedTrade(_ trade: WalletTradeActivity) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(trade.details.title).font(AppTypography.bodySemibold)
      if trade.isBridge {
        WalletBridgeProgressView(trade: trade, originName: networkName(trade.details.chain),
          destinationName: trade.details.destinationChain.map(networkName))
      } else {
        row("Status", trade.status.label)
        Text(verbatim: trade.transactionID)
          .font(AppTypography.caption).monospaced().textSelection(.enabled)
      }
    }
    .walletCard()
  }

  private func changeToken(_ token: Asset?, chain: String, side: TokenSide) {
    switch side {
    case .pay:
      if fromToken?.identity != token?.identity { amount = "" }
      if fromChain != chain { sender = "" }
      fromChain = chain
      fromToken = token
      if walletStore?.funding(walletID: fundingWalletID, family: fundingFamily) == nil {
        fundingWalletID = nil
      }
    case .receive:
      if toChain != chain { recipient = "" }
      toChain = chain
      toToken = token
    }
  }

  private func reversePair() {
    let input = (fromToken, fromChain)
    changeToken(toToken, chain: toChain, side: .pay)
    changeToken(input.0, chain: input.1, side: .receive)
    amount = ""
    price = ""
  }

  private func networkName(_ chain: String) -> String {
    chains.first { $0.id == chain }?.name ?? PortfolioFormat.chainName(chain)
  }

  private func field(_ label: String, text: Binding<String>, placeholder: String) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(label).font(AppTypography.caption).foregroundStyle(.secondary)
      TextField(placeholder, text: text).textFieldStyle(.roundedBorder).accessibilityLabel(label)
    }
  }

  private func row(_ label: String, _ value: String) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(label).foregroundStyle(.secondary)
      Spacer(minLength: 8)
      Text(value).monospacedDigit().multilineTextAlignment(.trailing).textSelection(.enabled)
    }.font(AppTypography.callout)
  }
}
