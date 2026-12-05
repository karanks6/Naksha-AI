import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import QRCode from 'qrcode';
import {
  ArrowRight,
  Compass,
  MapPin,
  QrCode,
  Search,
  ShieldCheck,
} from 'lucide-react';
import { fetchApprovedSites } from '../services/registryApi';
import { PlaceSubmission, SiteCategory } from '../types';

const SPECIMEN_SAMPLES = [
  {
    name: 'Brihadeeswara Temple',
    city: 'Thanjavur, Tamil Nadu',
    coords: '10.7828° N, 79.1318° E',
    slug: 'brihadeeswara-temple-thanjavur',
    type: 'UNESCO TEMPLE',
  },
  {
    name: 'Meenakshi Amman Temple',
    city: 'Madurai, Tamil Nadu',
    coords: '9.9195° N, 78.1193° E',
    slug: 'meenakshi-temple-madurai',
    type: 'LIVING HERITAGE',
  },
  {
    name: 'Shore Temple',
    city: 'Mahabalipuram, Tamil Nadu',
    coords: '12.6165° N, 80.1993° E',
    slug: 'shore-temple-mahabalipuram',
    type: 'PALLAVA MONUMENT',
  },
];

export function LandingPage() {
  const [sites, setSites] = useState<PlaceSubmission[]>([]);
  const [loading, setLoading] = useState(true);
  const [search, setSearch] = useState('');
  const [categoryFilter, setCategoryFilter] = useState<SiteCategory | 'all'>('all');
  const [specimenIdx, setSpecimenIdx] = useState(0);
  const [specimenQrSvg, setSpecimenQrSvg] = useState('');

  useEffect(() => {
    fetchApprovedSites()
      .then((list) => setSites(list))
      .catch(() => setSites([]))
      .finally(() => setLoading(false));
  }, []);

  const activeSpecimen = SPECIMEN_SAMPLES[specimenIdx];

  useEffect(() => {
    let mounted = true;
    const url = `https://naksha-ai-register.web.app/s/${activeSpecimen.slug}`;
    void QRCode.toString(url, {
      type: 'svg',
      margin: 1,
      errorCorrectionLevel: 'Q',
      color: { dark: '#102A25', light: '#FDFCF9' },
    }).then((svg) => {
      if (mounted) setSpecimenQrSvg(svg);
    });
    return () => {
      mounted = false;
    };
  }, [activeSpecimen.slug]);

  const filtered = sites.filter((s) => {
    if (categoryFilter !== 'all' && s.type !== categoryFilter) return false;
    const q = search.trim().toLowerCase();
    if (!q) return true;
    return (
      s.name.en.toLowerCase().includes(q) ||
      s.city.toLowerCase().includes(q) ||
      s.state.toLowerCase().includes(q) ||
      s.slug.toLowerCase().includes(q)
    );
  });

  const categories: { key: SiteCategory | 'all'; label: string }[] = [
    { key: 'all', label: 'All Sites' },
    { key: 'temple', label: 'Temples' },
    { key: 'fort', label: 'Forts' },
    { key: 'monument', label: 'Monuments' },
    { key: 'museum', label: 'Museums' },
    { key: 'park', label: 'Parks' },
  ];

  return (
    <main className="container" style={{ paddingTop: 34, paddingBottom: 32 }}>
      {/* Editorial Two-Column Masthead */}
      <section className="hero-grid reveal" style={{ marginBottom: 40 }}>
        <div>
          <span className="eyebrow" style={{ marginBottom: 16 }}>
            <Compass size={13} /> FOLIO 01 · CIVIC HERITAGE REGISTRY
          </span>

          <h1
            className="serif-heading"
            style={{
              margin: '0 0 18px',
              fontSize: 'clamp(2.55rem, 4.9vw, 4.05rem)',
            }}
          >
            Preserve every site&rsquo;s story, <em>etched</em> into living coordinates.
          </h1>

          <p
            style={{
              margin: '0 0 24px',
              color: 'var(--ink-body)',
              fontSize: '1.03rem',
              maxWidth: 580,
              lineHeight: 1.68,
            }}
          >
            Trusts, caretakers, and local historians can register any landmark with exact
            GPS bounds, verified photography, and guided stops. Once reviewed by an Admin,
            the generated QR plaque unlocks instantly inside the Naksha AI app.
          </p>

          <div style={{ display: 'flex', gap: 12, flexWrap: 'wrap', marginBottom: 26 }}>
            <Link to="/submit" className="btn btn-primary">
              Register a Heritage Place <ArrowRight size={17} />
            </Link>
            <a href="#live-directory" className="btn btn-outline">
              Explore Registry ({sites.length})
            </a>
          </div>

          <div
            style={{
              display: 'flex',
              gap: 24,
              flexWrap: 'wrap',
              paddingTop: 16,
              borderTop: '1px solid var(--border)',
              fontSize: '0.82rem',
              color: 'var(--muted)',
            }}
          >
            <div>
              <strong className="mono" style={{ color: 'var(--primary)', display: 'block', fontSize: '0.96rem' }}>
                DYNAMIC QR
              </strong>
              Update details without reprinting
            </div>
            <div>
              <strong className="mono" style={{ color: 'var(--primary)', display: 'block', fontSize: '0.96rem' }}>
                ADMIN VETTED
              </strong>
              Manual + Gemini AI curatorial review
            </div>
            <div>
              <strong className="mono" style={{ color: 'var(--primary)', display: 'block', fontSize: '0.96rem' }}>
                OFFLINE FIRST
              </strong>
              Cached cleanly in Naksha AI app
            </div>
          </div>
        </div>

        {/* Interactive Specimen Signboard Preview */}
        <div className="reveal-1">
          <div
            className="card"
            style={{
              padding: 22,
              background: 'var(--surface)',
              boxShadow: 'var(--shadow-md)',
            }}
          >
            <div
              style={{
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
                gap: 10,
                marginBottom: 14,
              }}
            >
              <span className="mono" style={{ fontSize: '0.72rem', color: 'var(--muted)', letterSpacing: '0.08em' }}>
                SPECIMEN SIGNBOARD PREVIEW
              </span>
              <span className="badge badge-approved">
                <ShieldCheck size={12} /> {activeSpecimen.type}
              </span>
            </div>

            <div
              style={{
                border: '1.5px solid var(--primary)',
                borderRadius: 14,
                padding: 20,
                background: 'linear-gradient(180deg, #FDFCF9 0%, #F4F0E7 100%)',
                display: 'flex',
                gap: 18,
                alignItems: 'center',
                flexWrap: 'wrap',
              }}
            >
              <div
                style={{
                  width: 118,
                  height: 118,
                  background: '#FDFCF9',
                  borderRadius: 10,
                  border: '1px solid var(--border)',
                  padding: 8,
                  flexShrink: 0,
                  margin: '0 auto',
                }}
                dangerouslySetInnerHTML={{ __html: specimenQrSvg }}
              />
              <div style={{ flex: '1 1 200px', minWidth: 180 }}>
                <div className="mono" style={{ fontSize: '0.68rem', color: 'var(--accent)', fontWeight: 700, letterSpacing: '0.09em' }}>
                  SCAN WITH NAKSHA AI
                </div>
                <h2 className="serif-heading" style={{ margin: '4px 0 4px', fontSize: '1.65rem' }}>
                  {activeSpecimen.name}
                </h2>
                <div style={{ fontSize: '0.84rem', color: 'var(--muted)', marginBottom: 8 }}>
                  {activeSpecimen.city}
                </div>
                <div
                  className="mono"
                  style={{
                    fontSize: '0.74rem',
                    color: 'var(--primary)',
                    background: 'var(--primary-soft)',
                    padding: '4px 8px',
                    borderRadius: 6,
                    display: 'inline-block',
                  }}
                >
                  {activeSpecimen.coords}
                </div>
              </div>
            </div>

            <div
              style={{
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
                gap: 8,
                marginTop: 14,
                flexWrap: 'wrap',
              }}
            >
              <span className="mono" style={{ fontSize: '0.72rem', color: 'var(--muted)' }}>
                Preview sample:
              </span>
              <div style={{ display: 'flex', gap: 6 }}>
                {SPECIMEN_SAMPLES.map((s, idx) => (
                  <button
                    key={s.slug}
                    type="button"
                    className={`pill-tab ${idx === specimenIdx ? 'active' : ''}`}
                    style={{ fontSize: '0.76rem', minHeight: 30, padding: '0 10px' }}
                    onClick={() => setSpecimenIdx(idx)}
                  >
                    {idx + 1}. {s.name.split(' ')[0]}
                  </button>
                ))}
              </div>
            </div>
          </div>
        </div>
      </section>

      {/* Architectural Numbered Workflow Ledger */}
      <section className="ledger-grid reveal-2" style={{ marginBottom: 46 }}>
        <div className="ledger-cell">
          <div className="mono" style={{ fontSize: '0.75rem', color: 'var(--accent)', fontWeight: 700, marginBottom: 8 }}>
            01 / SUBMISSION FOLIO
          </div>
          <h3 style={{ margin: '0 0 6px', fontSize: '1.08rem', fontWeight: 700 }}>
            Coordinates, Media &amp; Stops
          </h3>
          <p style={{ margin: 0, color: 'var(--muted)', fontSize: '0.89rem' }}>
            Pin the exact monument entrance on OpenStreetMap, upload compressed site photos,
            and claim a permanent URL slug.
          </p>
        </div>
        <div className="ledger-cell">
          <div className="mono" style={{ fontSize: '0.75rem', color: 'var(--accent)', fontWeight: 700, marginBottom: 8 }}>
            02 / CURATORIAL DESK
          </div>
          <h3 style={{ margin: '0 0 6px', fontSize: '1.08rem', fontWeight: 700 }}>
            Admin Verification &amp; Edit
          </h3>
          <p style={{ margin: 0, color: 'var(--muted)', fontSize: '0.89rem' }}>
            Admins verify facts, refine coordinates, polish scripts manually or via 1-click
            Gemini multilingual drafting, and publish live.
          </p>
        </div>
        <div className="ledger-cell">
          <div className="mono" style={{ fontSize: '0.75rem', color: 'var(--accent)', fontWeight: 700, marginBottom: 8 }}>
            03 / SIGNBOARD TO APP
          </div>
          <h3 style={{ margin: '0 0 6px', fontSize: '1.08rem', fontWeight: 700 }}>
            Print Once, Update Anytime
          </h3>
          <p style={{ margin: 0, color: 'var(--muted)', fontSize: '0.89rem' }}>
            Export crisp PNG, Vector SVG, or framed A4 plaques. Scanning inside Naksha AI
            syncs updates automatically.
          </p>
        </div>
      </section>

      {/* Filterable Approved Registry */}
      <section id="live-directory" className="reveal-3">
        <div
          style={{
            display: 'flex',
            alignItems: 'flex-end',
            justifyContent: 'space-between',
            gap: 18,
            flexWrap: 'wrap',
            paddingBottom: 16,
            borderBottom: '1px solid var(--border)',
            marginBottom: 20,
          }}
        >
          <div>
            <span className="mono" style={{ fontSize: '0.72rem', color: 'var(--primary)', letterSpacing: '0.09em' }}>
              PUBLISHED REGISTRY INDEX
            </span>
            <h2 className="serif-heading" style={{ margin: '4px 0 0', fontSize: '2.1rem' }}>
              Live Verified Heritage Sites
            </h2>
          </div>

          <div style={{ display: 'flex', gap: 12, flexWrap: 'wrap', alignItems: 'center' }}>
            <div className="pill-bar">
              {categories.map((cat) => (
                <button
                  key={cat.key}
                  type="button"
                  className={`pill-tab ${categoryFilter === cat.key ? 'active' : ''}`}
                  onClick={() => setCategoryFilter(cat.key)}
                >
                  {cat.label}
                </button>
              ))}
            </div>
            <div style={{ position: 'relative', minWidth: 230 }}>
              <Search
                size={15}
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
                style={{ paddingLeft: 35, minHeight: 40 }}
                placeholder="Search name, city, slug..."
                value={search}
                onChange={(e) => setSearch(e.target.value)}
              />
            </div>
          </div>
        </div>

        {loading ? (
          <div className="card card-pad" style={{ textAlign: 'center', color: 'var(--muted)', padding: '44px 20px' }}>
            Loading verified monument directory...
          </div>
        ) : filtered.length === 0 ? (
          <div className="card card-pad" style={{ textAlign: 'center', padding: '52px 24px' }}>
            <QrCode size={38} color="var(--primary)" style={{ marginBottom: 10 }} />
            <h3 className="serif-heading" style={{ margin: '0 0 8px', fontSize: '1.75rem' }}>
              {sites.length === 0
                ? 'Be the first to anchor a monument here.'
                : 'No published monuments match that filter.'}
            </h3>
            <p style={{ margin: '0 auto 20px', color: 'var(--muted)', maxWidth: 460 }}>
              {sites.length === 0
                ? 'Submit a local temple, fort, museum, or historic marker to receive an official Admin-approved QR plaque.'
                : 'Try clearing your category filter or search phrase.'}
            </p>
            <Link to="/submit" className="btn btn-primary btn-sm">
              Register Heritage Place
            </Link>
          </div>
        ) : (
          <div className="grid-3">
            {filtered.map((site) => (
              <Link
                key={site.slug}
                to={`/s/${site.slug}`}
                className="card card-interactive"
                style={{ overflow: 'hidden', display: 'flex', flexDirection: 'column' }}
              >
                <div className="site-card-media">
                  {site.thumbnail ? (
                    <img src={site.thumbnail} alt={site.name.en} />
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
                      <QrCode size={36} />
                    </div>
                  )}
                  <span
                    className="badge badge-approved"
                    style={{
                      position: 'absolute',
                      top: 12,
                      left: 12,
                      background: 'rgba(253, 252, 249, 0.94)',
                    }}
                  >
                    Live · v{site.version}
                  </span>
                </div>
                <div style={{ padding: 18, flex: 1, display: 'flex', flexDirection: 'column' }}>
                  <div
                    className="mono"
                    style={{
                      fontSize: '0.7rem',
                      color: 'var(--accent)',
                      fontWeight: 600,
                      textTransform: 'uppercase',
                      letterSpacing: '0.07em',
                      marginBottom: 4,
                    }}
                  >
                    {site.type} · {site.slug}
                  </div>
                  <h3 style={{ margin: '0 0 4px', fontSize: '1.14rem', fontWeight: 700 }}>
                    {site.name.en}
                  </h3>
                  <div
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      gap: 5,
                      fontSize: '0.84rem',
                      color: 'var(--muted)',
                      marginBottom: 10,
                    }}
                  >
                    <MapPin size={13} /> {site.city}, {site.state}
                  </div>
                  <p
                    style={{
                      margin: 0,
                      fontSize: '0.87rem',
                      color: 'var(--ink-body)',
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
