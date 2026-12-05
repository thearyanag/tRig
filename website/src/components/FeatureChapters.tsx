import React, { useState } from 'react';
import {
  CONTEXT_ITEMS,
  ContextSource,
  RESEARCH_PROMPTS,
} from '../data/trigData';

const CONTEXT_SOURCES: Array<{
  id: ContextSource;
  label: string;
  icon: string;
}> = [
  { id: 'telegram', label: 'Telegram', icon: '/images/icons/telegram.png' },
  { id: 'pumpfun', label: 'Pumpfun', icon: '/images/icons/pumpfun.png' },
  { id: 'fomo', label: 'Fomo', icon: '/images/icons/fomo.png' },
];

type ProviderId = 'codex' | 'claude' | 'grok' | 'gemini';

const AI_PROVIDERS: Array<{
  id: ProviderId;
  label: string;
  icon?: string;
}> = [
  { id: 'codex', label: 'Codex', icon: '/images/icons/codex.png' },
  { id: 'claude', label: 'Claude' },
  { id: 'grok', label: 'Grok', icon: '/images/icons/grok.png' },
  { id: 'gemini', label: 'Gemini', icon: '/images/icons/gemini.png' },
];

const ClaudeIcon: React.FC<{ size?: number }> = ({ size = 18 }) => (
  <svg
    width={size}
    height={size}
    viewBox="0 0 24 24"
    fill="none"
    aria-hidden="true"
    style={{ flexShrink: 0 }}
  >
    <g stroke="#D97757" strokeWidth="2.1" strokeLinecap="round">
      <line x1="12" y1="2.5" x2="12" y2="21.5" />
      <line x1="2.5" y1="12" x2="21.5" y2="12" />
      <line x1="5.28" y1="5.28" x2="18.72" y2="18.72" />
      <line x1="18.72" y1="5.28" x2="5.28" y2="18.72" />
      <line x1="8.36" y1="3.22" x2="15.64" y2="20.78" />
      <line x1="20.78" y1="8.36" x2="3.22" y2="15.64" />
    </g>
    <circle cx="12" cy="12" r="2.6" fill="#D97757" />
  </svg>
);

export const FeatureChapters: React.FC = () => {
  const [contextSource, setContextSource] = useState<ContextSource>('telegram');
  const [provider, setProvider] = useState<ProviderId>('codex');
  const [promptId, setPromptId] = useState<string>(RESEARCH_PROMPTS[0].id);
  const [touchSigned, setTouchSigned] = useState(false);

  const activeSourceMeta =
    CONTEXT_SOURCES.find((s) => s.id === contextSource) ?? CONTEXT_SOURCES[0];
  const activeProviderMeta =
    AI_PROVIDERS.find((p) => p.id === provider) ?? AI_PROVIDERS[0];
  const activePrompt =
    RESEARCH_PROMPTS.find((p) => p.id === promptId) ?? RESEARCH_PROMPTS[0];

  return (
    <div className="container">
      {/* Chapter 1: Chart-Native Execution */}
      <section id="execution" className="chapter">
        <div className="split-exec">
          <div>
            <div className="chapter-eyebrow">Chart-Native Execution</div>
            <h2 className="chapter-title">
              Drag exits right
              <br />
              on the chart.
            </h2>
            <p className="chapter-desc">
              Pull Limit, Take Profit, and Stop Loss lines directly on live Vela
              candlesticks. Every drag syncs straight to your trade ticket — no decimal
              copy-pasting across tabs.
            </p>

            <div className="exec-metrics">
              <div className="exec-row">
                <span className="exec-row-label">
                  <span className="dot dot-green" />
                  Take Profit · Draft
                </span>
                <span className="exec-val-green">$1.2252 (+100.8%)</span>
              </div>
              <div className="exec-row">
                <span className="exec-row-label">
                  <span className="dot dot-amber" />
                  Stop Loss · Draft
                </span>
                <span className="exec-val-amber">$0.3500 (-42.6%)</span>
              </div>
            </div>

            <div className="route-line">
              JUPITER · RELAY · LI.FI · FLASH — SOLANA &amp; 21 EVM CHAINS
            </div>
          </div>

          <div className="media-panel">
            <video
              src="/media/tpsl-loop.mp4"
              autoPlay
              loop
              muted
              playsInline
              aria-label="Live dragging of Take Profit and Stop Loss lines on BP chart inside tRig"
            />
          </div>
        </div>
      </section>

      {/* Chapter 2: Context Alpha + Local AI MCP */}
      <section id="context" className="chapter">
        <div className="dual-grid">
          {/* Left: Context Beside the Chart */}
          <div className="arch-card">
            <div>
              <div className="chapter-eyebrow">Telegram · Pumpfun · Fomo</div>
              <h3>Your alpha, beside the chart.</h3>
              <p>
                Connect Telegram, Pumpfun, and Fomo locally on your Mac to surface group
                chat mentions, holder callouts, and theses right next to the live tape.
              </p>
            </div>

            <div className="ctx-stage">
              <div className="ctx-tabs" role="tablist" aria-label="Context sources">
                {CONTEXT_SOURCES.map((src) => (
                  <button
                    key={src.id}
                    type="button"
                    role="tab"
                    aria-selected={contextSource === src.id}
                    className={`ctx-tab ${contextSource === src.id ? 'active' : ''}`}
                    onClick={() => setContextSource(src.id)}
                  >
                    <img
                      src={src.icon}
                      alt=""
                      className="brand-icon"
                      width={18}
                      height={18}
                    />
                    <span>{src.label}</span>
                  </button>
                ))}
              </div>

              <div className="ctx-stack">
                {CONTEXT_ITEMS[contextSource].map((item) => (
                  <div key={`${item.author}-${item.time}`} className="ctx-msg">
                    <div className="ctx-msg-top">
                      <span className="ctx-author">
                        <img
                          src={activeSourceMeta.icon}
                          alt=""
                          className="brand-icon-sm"
                          width={15}
                          height={15}
                        />
                        <span>{item.author}</span>
                      </span>
                      <span className="ctx-time">{item.time}</span>
                    </div>
                    <div className="ctx-text">
                      {item.ticker ? <span className="ticker-tag">{item.ticker}</span> : null}
                      {item.body}
                    </div>
                  </div>
                ))}
              </div>
            </div>
          </div>

          {/* Right: Local MCP Research */}
          <div id="research" className="arch-card">
            <div>
              <div className="chapter-eyebrow">Local MCP · Bring Your Own AI</div>
              <h3>Ask the AI you already pay for.</h3>
              <p>
                The Research bar connects your existing AI CLI to read-only local MCP tools
                for live positions, market structure, and relevant chats — no extra AI plan.
              </p>
            </div>

            <div className="mcp-stage">
              <div className="mcp-top">
                <div className="mcp-providers" role="tablist" aria-label="Supported AI providers">
                  {AI_PROVIDERS.map((p) => (
                    <button
                      key={p.id}
                      type="button"
                      role="tab"
                      aria-selected={provider === p.id}
                      className={`mcp-provider ${provider === p.id ? 'active' : ''}`}
                      onClick={() => setProvider(p.id)}
                    >
                      {p.icon ? (
                        <img
                          src={p.icon}
                          alt=""
                          className="brand-icon"
                          width={18}
                          height={18}
                        />
                      ) : (
                        <ClaudeIcon size={17} />
                      )}
                      <span>{p.label}</span>
                    </button>
                  ))}
                </div>
              </div>

              <div className="mcp-prompts">
                {RESEARCH_PROMPTS.map((item) => (
                  <button
                    key={item.id}
                    type="button"
                    className={`mcp-prompt-btn ${promptId === item.id ? 'active' : ''}`}
                    onClick={() => setPromptId(item.id)}
                  >
                    {item.label}
                  </button>
                ))}
              </div>

              <div className="mcp-tools">
                {activePrompt.tools.map((tool) => (
                  <span key={tool} className="mcp-tool">
                    ✓ {tool}
                  </span>
                ))}
              </div>

              <div className="mcp-answer">
                <div className="mcp-ro-row">
                  <span
                    style={{
                      color: 'var(--ink-muted)',
                      fontFamily: 'var(--font-mono)',
                      fontSize: 11,
                      display: 'inline-flex',
                      alignItems: 'center',
                      gap: 6,
                    }}
                  >
                    {activeProviderMeta.icon ? (
                      <img
                        src={activeProviderMeta.icon}
                        alt=""
                        className="brand-icon-sm"
                        width={14}
                        height={14}
                      />
                    ) : (
                      <ClaudeIcon size={14} />
                    )}
                    <span>{activeProviderMeta.label} · BP / Solana</span>
                  </span>
                  <span className="mcp-ro">Read-only MCP</span>
                </div>
                {activePrompt.answer}
              </div>
            </div>
          </div>
        </div>
      </section>

      {/* Chapter 3: Hardware-Grade Local Security */}
      <section id="security" className="chapter">
        <div className="security-band">
          <video
            className="security-video-bg"
            src="/media/touchid-loop.mp4"
            autoPlay
            loop
            muted
            playsInline
            aria-hidden="true"
          />
          <div className="security-scrim" />

          <div className="security-copy">
            <div className="chapter-eyebrow">Local-First Security</div>
            <h2 className="chapter-title">
              Sign locally
              <br />
              with Touch ID.
            </h2>
            <p className="chapter-desc">
              Create or import Solana and EVM wallets directly on your Mac. Your encrypted
              vault stays protected by macOS Keychain and the Secure Enclave — zero browser
              extensions, zero cloud custody.
            </p>
            <div className="security-specs">
              <span className="spec-pill">macOS Secure Enclave</span>
              <span className="spec-pill">Isolated Rust Signer</span>
              <span className="spec-pill">Keychain Encrypted</span>
            </div>
          </div>

          <div className="security-sheet-wrap">
            <div className="enclave-sheet">
              <div className="enclave-head">
                <div className="enclave-brand">
                  <img src="/images/trig-keycap.png" alt="" width={22} height={22} />
                  <span>tRig Vault</span>
                </div>
                <span className={`enclave-status ${touchSigned ? 'signed' : ''}`}>
                  {touchSigned ? '● Verified' : '● Awaiting Touch ID'}
                </span>
              </div>

              <div className="enclave-kv">
                <div className="enclave-row">
                  <span>Action</span>
                  <span>Authorize Local Signer</span>
                </div>
                <div className="enclave-row">
                  <span>Market</span>
                  <span>BP / USDC · Solana</span>
                </div>
                <div className="enclave-row">
                  <span>Exits</span>
                  <span>TP $1.2252 · SL $0.3500</span>
                </div>
                <div className="enclave-row">
                  <span>Hardware</span>
                  <span>P-256 Secure Enclave</span>
                </div>
              </div>

              <button
                type="button"
                className={`enclave-btn ${touchSigned ? 'signed' : ''}`}
                onClick={() => setTouchSigned((v) => !v)}
              >
                {touchSigned
                  ? '✓ Signed in Secure Enclave · Key Isolated'
                  : 'Test Touch ID Authorization'}
              </button>
            </div>
          </div>
        </div>
      </section>

      {/* Chapter 4: Unified Portfolio & WidgetKit */}
      <section id="portfolio" className="chapter">
        <div className="portfolio-head">
          <div>
            <div className="chapter-eyebrow">Unified Portfolio · WidgetKit</div>
            <h2 className="chapter-title">Every wallet. One live pulse.</h2>
          </div>
          <p className="chapter-desc" style={{ marginTop: 0 }}>
            Track holdings across your tRig wallet, Pumpfun, and Fomo together or by
            account — and pin a native macOS Portfolio Pulse widget to your desktop.
          </p>
        </div>

        <div className="portfolio-stage">
          <div className="media-panel">
            <img
              src="/images/portfolio-clean.png"
              alt="tRig unified Portfolio view showing $3,726.00 across Pumpfun, Fomo, and tRig wallet"
            />
          </div>

          <div className="widget-float" aria-label="Portfolio Pulse macOS Widget preview">
            <div className="widget-top">
              <span>Portfolio Pulse</span>
              <span className="widget-tag">macOS Widget</span>
            </div>
            <div className="widget-total">$3,726.00</div>
            <div className="widget-sub">All accounts · 3 connected sources</div>
            <div className="widget-sources">
              <span>Pumpfun</span>
              <span>Fomo</span>
              <span>tRig wallet</span>
            </div>
          </div>
        </div>
      </section>
    </div>
  );
};
