# tRig

**You already have the alpha. tRig makes you fast enough to use it.**

tRig is a native macOS trading workspace for active crypto traders. Press **⌘K**, paste a contract address, and see the chart, recent trades, and what your Telegram chats are saying about that token. Check your holdings and trade from the same window.

[Download tRig for Apple silicon](https://github.com/thearyanag/tRig/releases/latest)

Open the DMG and drag **tRig** into **Applications**. Requires macOS 14 or later.

## Features

- **Markets.** Search by ticker or contract address on Solana and supported EVM networks. Open an interactive chart, see recent trades, and save assets to your watchlist.
- **Telegram context.** Read discussions about the open token beside its chart. Messages are grouped by chat and topic, with replies and links back to Telegram.
- **Portfolio.** View holdings across your tRig wallet, Pumpfun, and Fomo together or by account. Connect Pumpfun and Fomo in Settings for read-only portfolio access.
- **Wallet and trading.** Create or import Solana and EVM wallets protected by macOS Keychain. Send, receive, swap, and bridge on supported networks. On Solana, Jupiter handles market swaps, limit orders, take-profit, and stop-loss.
- **AI research.** Use a supported AI CLI you’re already signed in to. Ask about the open market from the Research bar, which gives the model read-only tools for market data, holdings, and relevant Telegram discussions.

## Local storage and connected services

tRig keeps account sessions and an encrypted wallet vault on your Mac. macOS Keychain and the Secure Enclave protect access to the vault. Connected services receive the requests needed for market data, account access, and trading. If you use a cloud AI provider, it receives your prompts and the context retrieved by its research tool calls.

## Develop locally

The source build requires macOS 14 or later, Xcode with Swift 6.2, Rust/Cargo, and Node.js 22.12+ with npm.

```sh
./script/build_and_run.sh
```

The script builds and launches `dist/TradingWorkspace.app`. See the [development guide](docs/trading-workspace.md), [Telegram setup](docs/telegram-discussion.md), and [DMG packaging guide](docs/macos-dmg.md).

```sh
swift test
cargo test --manifest-path backend/trading-data/Cargo.toml --locked
node --test Tests/ChartHost/*.test.cjs Tests/ConnectionHost/*.test.cjs
```
