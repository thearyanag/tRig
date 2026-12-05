<p align="center">
  <img src="docs/images/trig-keycap.png" width="72" height="72" alt="tRig keycap icon">
</p>

<h1 align="center">tRig</h1>

<p align="center">
  <strong>You already have the alpha. tRig makes you fast enough to use it.</strong><br>
  A native macOS trading workspace for Solana and supported EVM markets.
</p>

<p align="center">
  <a href="https://github.com/thearyanag/tRig/releases/download/v0.1.7/tRig-0.1.7-mac-arm64.dmg"><strong>Download for Mac</strong></a> ·
  <a href="https://github.com/thearyanag/tRig/releases/tag/v0.1.7">Release notes</a><br>
  <sub>Apple silicon · macOS 14 or later</sub>
</p>

![Backpack in tRig Markets with Telegram discussion, a candlestick chart, recent trades, a trade ticket, and open positions](docs/images/trig-markets.png)

<p align="center"><sub>Backpack in Markets with Telegram context and open positions.</sub></p>

## Open your first market

Open the DMG and drag **tRig** into **Applications**. Once installed, tRig can download updates in the background and install them when you quit. Manage this in **Settings → Updates**.

1. Press <kbd>⌘</kbd><kbd>K</kbd>, then search by ticker or paste a contract address.
2. Connect Telegram in **Settings** to see discussions about the token under **Context**. For Solana tokens, connect Pumpfun and Fomo to also see holder callouts and theses beside the chart.
3. Check the chart and recent trades, add the token to your watchlist, or get a quote from the trade ticket.

## Portfolio, wallet, and research

- **Portfolio.** See holdings from your tRig wallet, Pumpfun, and Fomo together or by account. Connect Pumpfun and Fomo in Settings for read-only portfolio access.
- **Wallet and trading.** Create or import a Solana or EVM wallet. Send, receive, swap, and bridge on supported networks. On Solana, use Jupiter for market swaps, limit orders, take-profit, and stop-loss.
- **AI research.** Ask about the open market with a supported AI CLI you already use. The Research bar gives the model read-only tools for market data, holdings, and relevant Telegram discussions.

## Privacy

Account sessions and the encrypted wallet vault stay on your Mac. macOS Keychain and the Secure Enclave protect the vault. Connected services handle market data, account access, and trading requests. Cloud AI providers receive your prompts and the context retrieved by research tools.

## Third-party services

tRig is an independent trading and research project. It is not affiliated with, endorsed by, or sponsored by Pump.fun, Fomo, Telegram, or other integrated services. Third-party names, logos, and content belong to their respective owners.

Optional Pump.fun and Fomo integrations operate locally on your Mac, using your signed-in sessions to read portfolio information and token discussions. These integrations are unofficial and may change or become unavailable. Access remains subject to each provider’s terms and applicable law; connecting an account does not grant permission beyond those terms. tRig is not intended to circumvent access restrictions or infringe anyone’s privacy or intellectual-property rights.

Market data, community posts, and AI responses are provided for information and research, not investment advice. tRig supports real transactions involving financial risk.

## Build from source

See the [development guide](docs/trading-workspace.md) for build and test commands, [Telegram setup](docs/telegram-discussion.md) for local credentials, and the [DMG guide](docs/macos-dmg.md) for packaging.
