import React, { useEffect, useState } from 'react';
import { Navbar } from './components/Navbar';
import { HeroSection } from './components/HeroSection';
import { FeatureChapters } from './components/FeatureChapters';
import { ShortcutStrip } from './components/ShortcutStrip';
import { ClosingSection } from './components/ClosingSection';
import { CommandPaletteModal } from './components/CommandPaletteModal';
import { FilmModal } from './components/FilmModal';

export const App: React.FC = () => {
  const [cmdKOpen, setCmdKOpen] = useState(false);
  const [filmOpen, setFilmOpen] = useState(false);
  const [selectedMarketLabel, setSelectedMarketLabel] = useState<string | null>(null);

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault();
        setFilmOpen(false);
        setCmdKOpen((prev) => !prev);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, []);

  return (
    <div className="site-shell">
      <div className="hero-backdrop" aria-hidden="true">
        <div className="hero-ribs" />
        <div className="hero-haze" />
      </div>

      <Navbar onOpenCmdK={() => setCmdKOpen(true)} />

      <main>
        <HeroSection
          onOpenCmdK={() => setCmdKOpen(true)}
          onOpenFilm={() => setFilmOpen(true)}
          selectedMarketLabel={selectedMarketLabel}
        />
        <FeatureChapters />
        <ShortcutStrip onOpenCmdK={() => setCmdKOpen(true)} />
        <ClosingSection />
      </main>

      <CommandPaletteModal
        open={cmdKOpen}
        onClose={() => setCmdKOpen(false)}
        onSelectMarket={(label) => setSelectedMarketLabel(label)}
      />

      <FilmModal open={filmOpen} onClose={() => setFilmOpen(false)} />
    </div>
  );
};
