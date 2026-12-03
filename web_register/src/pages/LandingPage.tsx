import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { ArrowRight, MapPin, QrCode, Search, ShieldCheck, Sparkles } from 'lucide-react';
import { fetchApprovedSites } from '../services/registryApi';
import { PlaceSubmission } from '../types';

export function LandingPage() {
  const [sites, setSites] = useState<PlaceSubmission[]>([]);
  const [loading, setLoading] = useState(true);
  const [search, setSearch] = useState('');

  useEffect(() => {
    fetchApprovedSites()
      .then((list) => setSites(list))
      .catch(() => setSites([]))
      .finally(() => setLoading(false));
  }, []);

  const filtered = sites.filter((s) => {
    const q = search.trim().toLowerCase();
    if (!q) return true;
    return (
      s.name.en.toLowerCase().includes(q) ||
      s.city.toLowerCase().includes(q) ||
      s.state.toLowerCase().includes(q) ||
      s.slug.toLowerCase().includes(q)
    );
  });

  return (
    <main className="container" style={{ paddingTop: 36, paddingBottom: 64 }}>
      <section
        className="card card-pad"
        style={{
          padding: '38px 32px',
          background:
            'linear-gradient(135deg, #FCFBF8 0%, #EFEAE0 60%, #E1ECE9 100%)',
          marginBottom: 32,
        }}
      >
        <div
          style={{
            display: 'inline-flex',
            alignItems: 'center',
            gap: 8,
            padding: '5px 12px',
            borderRadius: 999,
            background: 'var(--primary-soft)',
            color: 'var(--primary)',
            fontSize: '0.78rem',
            fontWeight: 800,
            letterSpacing: '0.06em',
            textTransform: 'uppercase',
            marginBottom: 14,
          }}
        >
          <Sparkles size={14} /> Official Companion Registry for Naksha AI
        </div>

        <h1
          className="serif-heading"
          style={{
            margin: '0 0 12px',
            fontSize: 'clamp(2.2rem, 4.5vw, 3.3rem)',
            lineHeight: 1.06,
            maxWidth: 780,
          }}
        >
          Register a heritage monument, print its QR plaque, go live inside Naksha AI.
        </h1>

        <p
          style={{
            margin: '0 0 24px',
            color: 'var(--muted)',
            fontSize: '1.03rem',
            maxWidth: 680,
          }}
        >
          Site authorities, caretakers, and local historians can submit GPS coordinates,
          verified photos, walking stops, and visitor details. Once reviewed and approved by
          an Admin, any visitor scanning the on-site QR code in Naksha AI opens the live guide
          instantly.
        </p>

        <div style={{ display: 'flex', gap: 12, flexWrap: 'wrap' }}>
          <Link to="/submit" className="btn btn-primary">
            Register a Heritage Place <ArrowRight size={17} />
          </Link>
          <a href="#live-directory" className="btn btn-outline">
            Explore Approved Sites ({sites.length})
          </a>
        </div>
      </section>

      <section className="grid-3" style={{ marginBottom: 42 }}>
        <div className="card card-pad">
          <div style={{ color: 'var(--primary)', marginBottom: 10 }}>
            <MapPin size={24} />
          </div>
          <h3 style={{ margin: '0 0 6px', fontSize: '1.05rem' }}>
            1. Pin Coordinates & Photos
          </h3>
          <p style={{ margin: 0, color: 'var(--muted)', fontSize: '0.9rem' }}>
            Drop the monument entrance pin on the interactive map, upload verified site photos,
            and reserve your permanent QR URL.
          </p>
        </div>
        <div className="card card-pad">
          <div style={{ color: 'var(--accent)', marginBottom: 10 }}>
            <ShieldCheck size={24} />
          </div>
          <h3 style={{ margin: '0 0 6px', fontSize: '1.05rem' }}>
            2. Admin Review & AI Polish
          </h3>
          <p style={{ margin: 0, color: 'var(--muted)', fontSize: '0.9rem' }}>
            Naksha AI Admins verify coordinates, edit details manually or with Gemini AI
            multilingual translation, and publish cleanly.
          </p>
        </div>
        <div className="card card-pad">
          <div style={{ color: 'var(--ok)', marginBottom: 10 }}>
            <QrCode size={24} />
          </div>
          <h3 style={{ margin: '0 0 6px', fontSize: '1.05rem' }}>
            3. Mount Plaque & Scan Live
          </h3>
          <p style={{ margin: 0, color: 'var(--muted)', fontSize: '0.9rem' }}>
            Download printable SVG/PNG/A4 plaques. Updates publish dynamically without ever
            reprinting the signboard QR code.
          </p>
        </div>
      </section>

      <section id="live-directory">
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            gap: 16,
            flexWrap: 'wrap',
            marginBottom: 18,
          }}
        >
          <div>
            <h2 style={{ margin: 0, fontSize: '1.55rem', letterSpacing: '-0.02em' }}>
              Live Approved Places
            </h2>
            <p style={{ margin: '4px 0 0', color: 'var(--muted)', fontSize: '0.9rem' }}>
              Active monuments scannable right now in the Naksha AI Android app.
            </p>
          </div>
          <div style={{ position: 'relative', minWidth: 260, flex: '0 1 340px' }}>
            <Search
              size={16}
              style={{
                position: 'absolute',
                left: 12,
                top: '50%',
                transform: 'translateY(-50%)',
                color: 'var(--muted)',
              }}
            />
            <input
              className="input"
              style={{ paddingLeft: 36 }}
              placeholder="Search site, city, state..."
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </div>
        </div>

        {loading ? (
          <div className="card card-pad" style={{ textAlign: 'center', color: 'var(--muted)' }}>
            Loading verified heritage registry...
          </div>
        ) : filtered.length === 0 ? (
          <div className="card card-pad" style={{ textAlign: 'center' }}>
            <p style={{ margin: '0 0 12px', color: 'var(--muted)' }}>
              {sites.length === 0
                ? 'No community-registered sites published yet. Register the first monument now!'
                : 'No published places matched that filter.'}
            </p>
            <Link to="/submit" className="btn btn-primary btn-sm">
              Submit First Heritage Place
            </Link>
          </div>
        ) : (
          <div className="grid-3">
            {filtered.map((site) => (
              <Link
                key={site.slug}
                to={`/s/${site.slug}`}
                className="card"
                style={{ overflow: 'hidden', display: 'flex', flexDirection: 'column' }}
              >
                <div
                  style={{
                    height: 170,
                    background: 'var(--surface-alt)',
                    overflow: 'hidden',
                  }}
                >
                  {site.thumbnail ? (
                    <img
                      src={site.thumbnail}
                      alt={site.name.en}
                      style={{ width: '100%', height: '100%', objectFit: 'cover' }}
                    />
                  ) : (
                    <div
                      style={{
                        height: '100%',
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                        color: 'var(--muted)',
                      }}
                    >
                      <QrCode size={38} />
                    </div>
                  )}
                </div>
                <div style={{ padding: 16, flex: 1 }}>
                  <div
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      gap: 8,
                      marginBottom: 6,
                    }}
                  >
                    <span className="badge badge-approved">Live QR</span>
                    <span
                      style={{
                        fontSize: '0.74rem',
                        color: 'var(--muted)',
                        textTransform: 'uppercase',
                        fontWeight: 700,
                      }}
                    >
                      {site.type}
                    </span>
                  </div>
                  <h3 style={{ margin: '0 0 4px', fontSize: '1.08rem' }}>{site.name.en}</h3>
                  <div style={{ fontSize: '0.84rem', color: 'var(--muted)', marginBottom: 8 }}>
                    {site.city}, {site.state}
                  </div>
                  <p
                    style={{
                      margin: 0,
                      fontSize: '0.86rem',
                      color: 'var(--muted)',
                      display: '-webkit-box',
                      WebkitLineClamp: 2,
                      WebkitBoxOrient: 'vertical',
                      overflow: 'hidden',
                    }}
                  >
                    {site.summary.en}
                  </p>
                </div>
              </Link>
            ))}
          </div>
        )}
      </section>
    </main>
  );
}
