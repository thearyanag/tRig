export const DOWNLOAD_URL =
  'https://github.com/thearyanag/tRig/releases/download/v0.1.7/tRig-0.1.7-mac-arm64.dmg';

export const RELEASE_NOTES_URL =
  'https://github.com/thearyanag/tRig/releases/tag/v0.1.7';

export const GITHUB_URL = 'https://github.com/thearyanag/tRig';

export interface MarketItem {
  symbol: string;
  name: string;
  chain: string;
  ca: string;
  price: string;
  change: string;
  positive: boolean;
  icon?: string;
}

export const SAMPLE_MARKETS: MarketItem[] = [
  {
    symbol: 'BP',
    name: 'Backpack',
    chain: 'Solana',
    ca: 'BPxx...jPCy',
    price: '$0.69758',
    change: '+14.2%',
    positive: true,
    icon: '/images/tokens/bp.png',
  },
  {
    symbol: 'SOL',
    name: 'Solana',
    chain: 'Solana',
    ca: 'So11...1112',
    price: '$76.40',
    change: '+4.8%',
    positive: true,
    icon: '/images/tokens/sol.svg',
  },
  {
    symbol: 'JTO',
    name: 'Jito',
    chain: 'Solana',
    ca: 'jtoj...99kP',
    price: '$0.2550',
    change: '-2.1%',
    positive: false,
    icon: '/images/tokens/jto.svg',
  },
  {
    symbol: 'ETH',
    name: 'Ethereum',
    chain: 'Base · Arbitrum',
    ca: '0x4200...0006',
    price: '$2,184.20',
    change: '+3.1%',
    positive: true,
    icon: '/images/tokens/eth.svg',
  },
  {
    symbol: 'HYPE',
    name: 'Hyperliquid',
    chain: 'HyperEVM',
    ca: '0x5555...0001',
    price: '$24.85',
    change: '+6.4%',
    positive: true,
    icon: '/images/tokens/hype.svg',
  },
];

export type ContextSource = 'telegram' | 'pumpfun' | 'fomo';

export const CONTEXT_ITEMS: Record<
  ContextSource,
  Array<{ author: string; time: string; ticker?: string; body: string }>
> = {
  telegram: [
    {
      author: 'Market Notes · Maya',
      time: '5:41 PM',
      ticker: '$BP',
      body: 'Holding $0.61 cleanly after the volume spike. Watching liquidity before adding.',
    },
    {
      author: 'Market Notes · Noah',
      time: '5:43 PM',
      body: 'Pumpfun holders still adding here. Sizing in with TP resting above $1.20.',
    },
  ],
  pumpfun: [
    {
      author: 'Overdose_ai',
      time: '18d ago',
      ticker: '$BP',
      body: 'First project that ever got a full CFTC approval to establish a derivatives exchange.',
    },
    {
      author: 'Palmar',
      time: '2m ago',
      body: 'Accumulating spot BP through the pullback — holding multi-dollar thesis.',
    },
  ],
  fomo: [
    {
      author: 'watchingmarkets',
      time: '3d ago',
      ticker: '$BP',
      body: 'Clean structure after the liquidity reset — watching for continuation through $0.76.',
    },
    {
      author: 'solflow',
      time: '6h ago',
      body: 'Spot bid depth absorbing sell flow on Vela 1D candles with steady volume.',
    },
  ],
};

export interface ResearchPrompt {
  id: string;
  label: string;
  tools: string[];
  answer: string;
}

export const RESEARCH_PROMPTS: ResearchPrompt[] = [
  {
    id: 'exposure',
    label: 'BP exposure vs. sentiment',
    tools: ['get_my_position', 'get_asset_discussion', 'get_market_overview'],
    answer:
      'Exposure: 2,590 BP ($1,580 at $0.61 live) · Support $0.58 / Target $1.22. Market Notes and Pumpfun holder callouts point to steady accumulation around Backpack’s CFTC approval.',
  },
  {
    id: 'levels',
    label: 'Key levels & exit plan',
    tools: ['get_market_overview', 'get_open_orders'],
    answer:
      '24h range sits between $0.58079 and $0.69758 on $1.3M volume. Resting Take Profit at $1.2252 (+100.8%) and Stop Loss at $0.3500 execute independently via Jupiter.',
  },
  {
    id: 'chats',
    label: 'Summarize Telegram alpha',
    tools: ['get_asset_discussion'],
    answer:
      'Market Notes flagged BP defending $0.61 after the spike, with Maya waiting for daily close confirmation and Noah tracking spot liquidity before sizing in.',
  },
];
