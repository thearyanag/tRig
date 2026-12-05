import React from 'react';
import { DOWNLOAD_URL } from '../data/trigData';

interface HeroSectionProps {
  onOpenCmdK: () => void;
  onOpenFilm: () => void;
  selectedMarketLabel: string | null;
}

export const HeroSection: React.FC<HeroSectionProps> = ({
  onOpenCmdK,
  onOpenFilm,
  selectedMarketLabel,
}) => {
  return (
    <section id="top" className="hero container">
      <h1 className="hero-h1">
        You already have the alpha.
        <span className="hero-h1-sub">tRig makes you fast enough to use it.</span>
      </h1>

      <p className="hero-lead">
        A native macOS trading workspace for Solana and 21 EVM chains — live charts,
        Telegram context, Touch ID signing, and local AI in one window.
      </p>

      <div className="hero-actions">
        <a href={DOWNLOAD_URL} className="btn-primary">
          <svg
            width="14"
            height="16"
            viewBox="0 0 14 17"
            fill="currentColor"
            aria-hidden="true"
          >
            <path d="M11.6 9.1c0-2 1.6-3 1.7-3.1-.9-1.4-2.4-1.6-2.9-1.6-1.2-.1-2.4.7-3 .7-.6 0-1.6-.7-2.6-.7-1.3 0-2.6.8-3.3 2-.1.2-1.4 2.5-.3 6 .6 1.4 1.4 3 2.5 2.9 1 0 1.4-.6 2.6-.6 1.2 0 1.5.6 2.6.6 1.1 0 1.8-1.4 2.4-2.8.8-1.5 1.1-3 1.1-3.1-.1 0-2.1-.8-2.1-3.3zM9.4 3.2c.6-.7 1-1.7.9-2.7-.9 0-1.9.6-2.5 1.3-.5.6-1 1.6-.9 2.6 1 .1 1.9-.5 2.5-1.2z" />
          </svg>
          <span>Download for Mac</span>
        </a>

        <button type="button" className="btn-ghost" onClick={onOpenFilm}>
          <svg
            width="13"
            height="13"
            viewBox="0 0 16 16"
            fill="currentColor"
            aria-hidden="true"
          >
            <path d="M4.2 2.7a.75.75 0 0 1 1.13-.65l8.5 5.25a.75.75 0 0 1 0 1.28l-8.5 5.25A.75.75 0 0 1 4.2 13.2V2.7z" />
          </svg>
          <span>Watch Film · 0:35</span>
        </button>
      </div>

      <div className="hero-meta">v0.1.7 · Apple Silicon · macOS 14+ · SwiftUI &amp; Rust</div>

      <div className="hero-stage">
        <div className="window-bezel">
          <div className="window-frame">
            <img
              src="/images/trig-markets.png"
              alt="tRig native macOS Markets workspace showing Backpack BP candlestick chart, Telegram Market Notes discussion, recent trades, trade ticket, and positions"
            />
            <button
              type="button"
              className="window-search-hotspot"
              onClick={onOpenCmdK}
              aria-label="Try interactive Command Palette"
              title="Click or press ⌘K to try Command Palette"
            />
          </div>
        </div>

        <div className="stage-hint">
          <button
            type="button"
            onClick={onOpenCmdK}
            style={{
              background: 'none',
              border: 'none',
              cursor: 'pointer',
              display: 'inline-flex',
              alignItems: 'center',
              justifyContent: 'center',
              flexWrap: 'wrap',
              gap: 8,
              color: 'inherit',
            }}
          >
            <span>Press</span>
            <span className="kbd">⌘</span>
            <span className="kbd">K</span>
            <span>
              {selectedMarketLabel
                ? `Focused ${selectedMarketLabel} — try another ticker or paste any CA`
                : 'to jump to any ticker or contract address'}
            </span>
          </button>
        </div>
      </div>
    </section>
  );
};
