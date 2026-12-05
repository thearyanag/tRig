import React, { useEffect } from 'react';

interface FilmModalProps {
  open: boolean;
  onClose: () => void;
}

export const FilmModal: React.FC<FilmModalProps> = ({ open, onClose }) => {
  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [open, onClose]);

  if (!open) return null;

  return (
    <div
      className="modal-backdrop film-backdrop"
      role="dialog"
      aria-modal="true"
      aria-label="tRig Launch Film"
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div className="film-dialog">
        <div className="film-bar">
          <span>tRig — Launch Film (0:35)</span>
          <button type="button" className="film-close" onClick={onClose}>
            Close · ESC
          </button>
        </div>
        <video src="/media/trig-launch.mp4" controls autoPlay playsInline />
      </div>
    </div>
  );
};
