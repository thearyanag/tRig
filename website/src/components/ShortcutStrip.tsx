import React from 'react';

interface ShortcutStripProps {
  onOpenCmdK: () => void;
}

export const ShortcutStrip: React.FC<ShortcutStripProps> = ({ onOpenCmdK }) => {
  const scrollTo = (id: string) => {
    document.getElementById(id)?.scrollIntoView({ behavior: 'smooth' });
  };

  return (
    <section className="shortcuts-wrap container">
      <div className="chapter-eyebrow">Hardware Ergonomics</div>
      <h2 className="chapter-title">Built for your hands, not browser tabs.</h2>

      <div className="keycap-row">
        <button type="button" className="keycap-card" onClick={onOpenCmdK}>
          <span className="keycap-physical">⌘K</span>
          <span className="keycap-caption">Jump to any ticker or CA</span>
        </button>

        <button
          type="button"
          className="keycap-card"
          onClick={() => scrollTo('execution')}
        >
          <span className="keycap-physical">TP / SL</span>
          <span className="keycap-caption">Drag exits on Vela candles</span>
        </button>

        <button
          type="button"
          className="keycap-card"
          onClick={() => scrollTo('context')}
        >
          <span className="keycap-physical">⌘1</span>
          <span className="keycap-caption">Inspect Telegram &amp; callouts</span>
        </button>

        <button
          type="button"
          className="keycap-card"
          onClick={() => scrollTo('security')}
        >
          <span className="keycap-physical">⌘↵</span>
          <span className="keycap-caption">Sign with Touch ID</span>
        </button>

        <button
          type="button"
          className="keycap-card"
          onClick={() => scrollTo('research')}
        >
          <span className="keycap-physical">⌘J</span>
          <span className="keycap-caption">Query local MCP AI</span>
        </button>
      </div>
    </section>
  );
};
