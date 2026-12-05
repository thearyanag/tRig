import React, { useEffect, useMemo, useRef, useState } from 'react';
import { MarketItem, SAMPLE_MARKETS } from '../data/trigData';

interface CommandPaletteModalProps {
  open: boolean;
  onClose: () => void;
  onSelectMarket: (label: string) => void;
}

export const CommandPaletteModal: React.FC<CommandPaletteModalProps> = ({
  open,
  onClose,
  onSelectMarket,
}) => {
  const [query, setQuery] = useState('');
  const [activeIndex, setActiveIndex] = useState(0);
  const inputRef = useRef<HTMLInputElement>(null);

  useEffect(() => {
    if (open) {
      setQuery('');
      setActiveIndex(0);
      requestAnimationFrame(() => inputRef.current?.focus());
    }
  }, [open]);

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return SAMPLE_MARKETS;
    const matches = SAMPLE_MARKETS.filter(
      (m) =>
        m.symbol.toLowerCase().includes(q) ||
        m.name.toLowerCase().includes(q) ||
        m.chain.toLowerCase().includes(q) ||
        m.ca.toLowerCase().includes(q),
    );
    if (matches.length > 0) return matches;
    const customCa: MarketItem = {
      symbol: q.length > 12 ? 'CA' : q.toUpperCase(),
      name: q.length > 12 ? 'Inspect contract address' : `Search "${query.trim()}"`,
      chain: q.startsWith('0x') ? 'EVM Auto-detect' : 'Solana',
      ca: q.length > 14 ? `${q.slice(0, 6)}...${q.slice(-4)}` : 'Live quote lookup',
      price: 'Open',
      change: '⌘↵',
      positive: true,
    };
    return [customCa];
  }, [query]);

  useEffect(() => {
    setActiveIndex(0);
  }, [query]);

  if (!open) return null;

  const handleKeyDown = (e: React.KeyboardEvent) => {
    if (e.key === 'Escape') {
      e.preventDefault();
      onClose();
    } else if (e.key === 'ArrowDown') {
      e.preventDefault();
      setActiveIndex((i) => (i + 1) % filtered.length);
    } else if (e.key === 'ArrowUp') {
      e.preventDefault();
      setActiveIndex((i) => (i - 1 + filtered.length) % filtered.length);
    } else if (e.key === 'Enter') {
      e.preventDefault();
      const chosen = filtered[activeIndex];
      if (chosen) {
        onSelectMarket(`${chosen.symbol} (${chosen.chain})`);
        onClose();
      }
    }
  };

  return (
    <div
      className="modal-backdrop"
      role="dialog"
      aria-modal="true"
      aria-label="tRig Command Palette"
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div className="cmdk-dialog" onKeyDown={handleKeyDown}>
        <div className="cmdk-input-row">
          <svg
            width="16"
            height="16"
            viewBox="0 0 24 24"
            fill="none"
            stroke="#7f8899"
            strokeWidth="2"
            strokeLinecap="round"
            aria-hidden="true"
          >
            <circle cx="11" cy="11" r="7" />
            <path d="m20 20-3.5-3.5" />
          </svg>
          <input
            ref={inputRef}
            className="cmdk-input"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Search tokens or paste a Solana / EVM contract address..."
          />
          <span className="kbd">ESC</span>
        </div>

        <div className="cmdk-list">
          {filtered.map((item, idx) => (
            <button
              key={`${item.symbol}-${item.ca}`}
              type="button"
              className={`cmdk-item ${idx === activeIndex ? 'selected' : ''}`}
              onMouseEnter={() => setActiveIndex(idx)}
              onClick={() => {
                onSelectMarket(`${item.symbol} (${item.chain})`);
                onClose();
              }}
            >
              <div className="cmdk-item-left">
                <div className="cmdk-badge">
                  {item.icon ? (
                    <img src={item.icon} alt={item.symbol} />
                  ) : (
                    item.symbol.slice(0, 3)
                  )}
                </div>
                <div>
                  <div className="cmdk-name">
                    {item.symbol}{' '}
                    <span style={{ color: 'var(--ink-secondary)', fontWeight: 400 }}>
                      {item.name}
                    </span>
                  </div>
                  <div className="cmdk-ca">
                    {item.chain} · {item.ca}
                  </div>
                </div>
              </div>

              <div className="cmdk-price">
                <div style={{ color: 'var(--ink)' }}>{item.price}</div>
                <div
                  style={{
                    fontSize: 11,
                    color: item.positive ? 'var(--green)' : 'var(--red)',
                  }}
                >
                  {item.change}
                </div>
              </div>
            </button>
          ))}
        </div>

        <div className="cmdk-footer">
          <span>↑↓ Navigate · ↵ Open market</span>
          <span>Solana + 21 EVM chains</span>
        </div>
      </div>
    </div>
  );
};
