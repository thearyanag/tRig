import React from 'react';
import {
  DOWNLOAD_URL,
  GITHUB_URL,
  RELEASE_NOTES_URL,
} from '../data/trigData';

export const ClosingSection: React.FC = () => {
  return (
    <div className="container">
      <section className="closing">
        <div className="keycap-video-wrap">
          <video
            src="/media/keycap-loop.mp4"
            autoPlay
            loop
            muted
            playsInline
            aria-label="tRig anodized aluminum keycap"
          />
        </div>

        <h2>Built for Apple Silicon.</h2>
        <p className="closing-sub">
          Open the signed DMG, drag tRig into Applications, hit ⌘K, and trade at native
          speed. Background updates via Sparkle.
        </p>

        <div className="hero-actions" style={{ marginTop: 0 }}>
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
            <span>Download tRig v0.1.7</span>
          </a>

          <a
            href={RELEASE_NOTES_URL}
            target="_blank"
            rel="noreferrer"
            className="btn-ghost"
          >
            Release Notes ↗
          </a>
        </div>

        <div className="hero-meta">macOS 14 or later · arm64 · Signed DMG</div>
      </section>

      <footer className="footer">
        <div className="footer-top">
          <div className="nav-brand" style={{ fontSize: 14 }}>
            <img src="/images/trig-keycap.png" alt="tRig" width={20} height={20} />
            <span>tRig</span>
          </div>

          <div className="footer-links">
            <a href={DOWNLOAD_URL}>Download DMG</a>
            <a href={RELEASE_NOTES_URL} target="_blank" rel="noreferrer">
              Changelog
            </a>
            <a href={GITHUB_URL} target="_blank" rel="noreferrer">
              GitHub
            </a>
          </div>
        </div>

        <p className="footer-legal">
          tRig is an independent trading and research project, not affiliated with or
          endorsed by Pump.fun, Fomo, Telegram, or integrated venues. Account sessions and
          the encrypted wallet vault stay local on your Mac via macOS Keychain and the
          Secure Enclave. Market data, community posts, and AI responses are for research
          only, not investment advice.
        </p>
      </footer>
    </div>
  );
};
