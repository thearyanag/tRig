import React from 'react';
import { DOWNLOAD_URL } from '../data/trigData';

interface NavbarProps {
  onOpenCmdK: () => void;
}

export const Navbar: React.FC<NavbarProps> = ({ onOpenCmdK }) => {
  return (
    <header className="nav-wrap">
      <nav className="nav" aria-label="Primary">
        <a href="#top" className="nav-brand">
          <img src="/images/trig-keycap.png" alt="tRig" width={26} height={26} />
          <span>tRig</span>
        </a>

        <div className="nav-links">
          <a href="#execution">Markets</a>
          <a href="#context">Context</a>
          <a href="#security">Security</a>
          <a href="#portfolio">Portfolio</a>
        </div>

        <div className="nav-right">
          <button
            type="button"
            className="nav-cmd-btn"
            onClick={onOpenCmdK}
            aria-label="Open Command Palette"
          >
            <span>Search</span>
            <span>⌘K</span>
          </button>
          <a href={DOWNLOAD_URL} className="btn-primary btn-primary-sm">
            Download
          </a>
        </div>
      </nav>
    </header>
  );
};
