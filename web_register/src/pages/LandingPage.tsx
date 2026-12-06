import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import QRCode from 'qrcode';
import {
  ArrowRight,
  ArrowLeft,
  ArrowUpRight,
  Landmark,
  MapPin,
  QrCode,
  Search,
} from 'lucide-react';
import { fetchApprovedSites } from '../services/registryApi';
import { PlaceSubmission, SiteCategory } from '../types';

const thanjavur = new URL('../../../assets/images/brihadeeswara.jpg', import.meta.url).href;
const madurai = new URL('../../../assets/images/meenakshi.jpg', import.meta.url).href;
const shore = new URL('../../../assets/images/shore_temple.jpg', import.meta.url).href;

const SPECIMEN_SAMPLES = [
  {
    name: 'Brihadeeswara Temple',
    city: 'Thanjavur, Tamil Nadu',
    slug: 'brihadeeswara-temple-thanjavur',
    image: thanjavur,
    credit: 'Rainer Halama / UnpetitproleX · CC BY-SA 4.0',
  },
  {
    name: 'Meenakshi Amman Temple',
    city: 'Madurai, Tamil Nadu',
    slug: 'meenakshi-temple-madurai',
    image: madurai,
    credit: 'எஸ்ஸார் · CC BY 3.0',
  },
  {
    name: 'Shore Temple',
    city: 'Mahabalipuram, Tamil Nadu',
    slug: 'shore-temple-mahabalipuram',
    image: shore,
    credit: 'Swarna1311 · CC BY-SA 4.0',
  },
];

export function LandingPage() {
  const [sites, setSites] = useState<PlaceSubmission[]>([]);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState(false);
  const [attempt, setAttempt] = useState(0);
  const [search, setSearch] = useState('');
  const [categoryFilter, setCategoryFilter] = useState<SiteCategory | 'all'>('all');
  const [specimenIdx, setSpecimenIdx] = useState(0);
  const [specimenQrSvg, setSpecimenQrSvg] = useState('');

  useEffect(() => {
    let current = true;
    setLoading(true);
    setLoadError(false);
    fetchApprovedSites()
      .then((list) => { if (current) setSites(list); })
      .catch(() => { if (current) setLoadError(true); })
      .finally(() => { if (current) setLoading(false); });
    return () => { current = false; };
  }, [attempt]);

  const activeSpecimen = SPECIMEN_SAMPLES[specimenIdx];

  useEffect(() => {
    let mounted = true;
    const url = `https://naksha-ai-register.web.app/s/${activeSpecimen.slug}`;
    void QRCode.toString(url, {
      type: 'svg',
      margin: 4,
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
    <main className="container landing">
      <section className="cover reveal" aria-labelledby="cover-title">
        <div className="cover-intro">
          <p className="kicker"><span className="short-rule" /> Indian heritage registry</p>
          <h1 id="cover-title">A field guide to <em>India’s heritage.</em></h1>
          <p className="cover-deck">Explore the places that hold India’s stories. Add a landmark, map its walking route, and share its audio guide through a single QR plaque.</p>
          <div className="cover-actions">
            <a href="#live-directory" className="btn btn-primary">Explore the directory <ArrowRight size={17} /></a>
            <Link to="/submit" className="text-action">Register a place <ArrowUpRight size={16} /></Link>
          </div>
        </div>
        <figure className="field-photo">
          <img key={activeSpecimen.slug} src={activeSpecimen.image} alt={activeSpecimen.name + ', ' + activeSpecimen.city} />
          <figcaption>
            <div className="photo-caption" aria-live="polite">
              <span className="photo-location"><MapPin size={13} /> {activeSpecimen.city}</span>
              <strong>{activeSpecimen.name}</strong>
              <small>{activeSpecimen.credit}</small>
            </div>
            <div className="photo-controls">
              <button aria-label="Previous featured site" onClick={() => setSpecimenIdx((i) => (i - 1 + SPECIMEN_SAMPLES.length) % SPECIMEN_SAMPLES.length)}><ArrowLeft size={18} /></button>
              <button aria-label="Next featured site" onClick={() => setSpecimenIdx((i) => (i + 1) % SPECIMEN_SAMPLES.length)}><ArrowRight size={18} /></button>
            </div>
          </figcaption>
        </figure>
      </section>
      {/* Filterable Approved Registry */}
      <section id="live-directory" className="reveal-3">
        <header className="directory-head">
          <div><p className="kicker"><Landmark size={15} /> Public collection</p>
            <h2 className="serif-heading">Heritage directory</h2>
          </div>
          <div className="directory-tools">
            <div className="pill-bar">
              {categories.map((cat) => (
                <button
                  key={cat.key}
                  type="button"
                  className={`pill-tab ${categoryFilter === cat.key ? 'active' : ''}`}
                  aria-pressed={categoryFilter === cat.key}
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
                aria-label="Search the heritage directory" placeholder="Search places or cities"
                value={search}
                onChange={(e) => setSearch(e.target.value)}
              />
            </div>
          </div>
        </header>

        {loading ? (
          <div className="card card-pad" style={{ textAlign: 'center', color: 'var(--muted)', padding: '44px 20px' }}>
            Loading published places…
          </div>
        ) : loadError ? (
          <div className="card card-pad" role="status">
            <h3 className="serif-heading">The directory couldn’t load.</h3>
            <button className="btn btn-outline" onClick={() => setAttempt((value) => value + 1)}>Try again</button>
          </div>
        ) : filtered.length === 0 ? (
          <div className="card card-pad" style={{ textAlign: 'center', padding: '52px 24px' }}>
            <QrCode size={38} color="var(--primary)" style={{ marginBottom: 10 }} />
            <h3 className="serif-heading" style={{ margin: '0 0 8px', fontSize: '1.75rem' }}>
              {sites.length === 0
                ? 'The collection starts here.'
                : 'No published monuments match that filter.'}
            </h3>
            <p style={{ margin: '0 auto 20px', color: 'var(--muted)', maxWidth: 460 }}>
              {sites.length === 0
                ? 'Know a place that belongs here? Submit it for review and a shareable QR guide.'
                : 'Try clearing your category filter or search phrase.'}
            </p>
            {sites.length === 0 ? <Link to="/submit" className="btn btn-primary btn-sm">Register a place</Link> :
              <button className="btn btn-outline" onClick={() => { setSearch(''); setCategoryFilter('all'); }}>Clear filters</button>}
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
      <section className="plaque-note">
        <div className="sample-qr" aria-label={'Sample QR code for ' + activeSpecimen.name} role="img" dangerouslySetInnerHTML={{ __html: specimenQrSvg }} />
        <div><p className="kicker">Sample site plaque</p><h2 className="serif-heading">{activeSpecimen.name}</h2>
          <p>Scan in Naksha AI to open the guide. Each published place has a permanent QR code for its signboard.</p>
        </div>
      </section>
    </main>
  );
}
