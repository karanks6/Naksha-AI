import { Link } from 'react-router-dom';

export function FooterColophon() {
  return (
    <footer className="footer-colophon no-print">
      <div className="container">
        <div
          style={{
            display: 'flex',
            justifyContent: 'space-between',
            alignItems: 'flex-start',
            gap: 28,
            flexWrap: 'wrap',
          }}
        >
          <div style={{ maxWidth: 420 }}>
            <div className="mono" style={{ fontSize: '0.74rem', color: 'var(--primary)', fontWeight: 700, letterSpacing: '0.1em' }}>
              NAKSHA AI · PUBLIC HERITAGE ARCHIVE
            </div>
            <h3 className="serif-heading" style={{ margin: '6px 0 8px', fontSize: '1.65rem' }}>
              Connecting physical monuments to <em>living</em> multilingual audio tours.
            </h3>
            <p style={{ margin: 0, fontSize: '0.86rem', color: 'var(--muted)' }}>
              Submissions are curated and verified before going live so physical QR plaques
              remain reliable, accurate, and freely scannable inside Naksha AI.
            </p>
          </div>

          <div style={{ display: 'flex', gap: 40, flexWrap: 'wrap' }}>
            <div>
              <div className="field-label" style={{ marginBottom: 8 }}>Portal</div>
              <div style={{ display: 'flex', flexDirection: 'column', gap: 6, fontSize: '0.86rem', color: 'var(--muted)' }}>
                <Link to="/">Live Directory</Link>
                <Link to="/submit">Register a Place</Link>
                <Link to="/dashboard">Contributor Dashboard</Link>
              </div>
            </div>
            <div>
              <div className="field-label" style={{ marginBottom: 8 }}>QR Standard</div>
              <div style={{ display: 'flex', flexDirection: 'column', gap: 6, fontSize: '0.82rem', color: 'var(--muted)' }}>
                <span className="mono">https://naksha-ai-register.web.app/s/&lt;slug&gt;</span>
                <span className="mono">naksha://site/&lt;slug&gt;</span>
              </div>
            </div>
          </div>
        </div>
      </div>
    </footer>
  );
}
