import { useEffect, useState } from 'react';
import { Link, useParams } from 'react-router-dom';
import { Clock, Compass, IndianRupee, MapPin, Smartphone } from 'lucide-react';
import { LocationMapPicker } from '../components/LocationMapPicker';
import { fetchApprovedSiteBySlug } from '../services/registryApi';
import { PlaceSubmission } from '../types';

export function PublicSitePage() {
  const { slug } = useParams();
  const [site, setSite] = useState<PlaceSubmission | null>(null);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    if (!slug) {
      setLoading(false);
      return;
    }
    fetchApprovedSiteBySlug(slug)
      .then((res) => setSite(res))
      .catch(() => setSite(null))
      .finally(() => setLoading(false));
  }, [slug]);

  if (loading) {
    return (
      <main className="container" style={{ paddingTop: 42 }}>
        <div className="card card-pad">Loading monument guide...</div>
      </main>
    );
  }

  if (!site) {
    return (
      <main className="container" style={{ paddingTop: 42 }}>
        <div className="card card-pad" style={{ maxWidth: 560, margin: '0 auto', textAlign: 'center' }}>
          <span className="badge badge-pending" style={{ marginBottom: 10 }}>
            Pending Verification or Not Found
          </span>
          <h1 style={{ margin: '0 0 8px' }}>Guide not live yet</h1>
          <p style={{ color: 'var(--muted)', marginBottom: 20 }}>
            The QR ID <code>{slug}</code> is either awaiting Admin approval or has not been
            published to the public Naksha AI registry yet.
          </p>
          <Link to="/" className="btn btn-primary">
            Explore Live Places
          </Link>
        </div>
      </main>
    );
  }

  const deepLink = `naksha://site/${site.slug}`;

  return (
    <main className="container" style={{ paddingTop: 28, paddingBottom: 64 }}>
      <div
        className="card card-pad"
        style={{
          marginBottom: 20,
          background: 'linear-gradient(120deg, #164E46 0%, #1E6359 100%)',
          color: '#ffffff',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          gap: 16,
          flexWrap: 'wrap',
        }}
      >
        <div>
          <div style={{ fontSize: '0.74rem', fontWeight: 700, opacity: 0.85, letterSpacing: '0.08em' }}>
            OPEN AUDIO GUIDE IN MOBILE APP
          </div>
          <div style={{ fontSize: '1.05rem', fontWeight: 700 }}>
            Experience GPS-guided hands-free narration inside Naksha AI
          </div>
        </div>
        <a
          href={deepLink}
          className="btn"
          style={{ background: '#FCFBF8', color: '#164E46' }}
        >
          <Smartphone size={17} /> Open in Naksha AI App
        </a>
      </div>

      <div className="split-panel">
        <div style={{ display: 'flex', flexDirection: 'column', gap: 18 }}>
          <div className="card" style={{ overflow: 'hidden' }}>
            {site.thumbnail && (
              <img
                src={site.thumbnail}
                alt={site.name.en}
                style={{ width: '100%', maxHeight: 340, objectFit: 'cover' }}
              />
            )}
            <div className="card-pad">
              <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', marginBottom: 8 }}>
                <span className="badge badge-approved">Verified Guide · v{site.version}</span>
                {site.unesco && <span className="badge badge-pending">UNESCO Heritage</span>}
                <span className="badge badge-draft">{site.type}</span>
              </div>

              <h1 style={{ margin: '0 0 6px', fontSize: '2rem', letterSpacing: '-0.02em' }}>
                {site.name.en}
              </h1>
              {Object.entries(site.name)
                .filter(([k, v]) => k !== 'en' && v)
                .map(([k, v]) => (
                  <div key={k} style={{ color: 'var(--primary)', fontWeight: 700, marginBottom: 4 }}>
                    {v}
                  </div>
                ))}
              <div style={{ color: 'var(--muted)', display: 'flex', alignItems: 'center', gap: 6, marginBottom: 16 }}>
                <MapPin size={15} /> {site.city}, {site.state}
              </div>

              <p style={{ margin: 0, fontSize: '1.02rem', lineHeight: 1.65 }}>
                {site.summary.en}
              </p>

              {site.imageAttribution && (
                <div className="field-hint" style={{ marginTop: 12 }}>
                  Photo credit: {site.imageAttribution}
                </div>
              )}
            </div>
          </div>

          {site.pois.length > 0 && (
            <div className="card card-pad">
              <h2 style={{ margin: '0 0 14px', fontSize: '1.25rem' }}>
                Audio Tour Stops ({site.pois.length})
              </h2>
              <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
                {site.pois.map((poi, idx) => (
                  <div
                    key={poi.id}
                    style={{
                      padding: 14,
                      borderRadius: 12,
                      background: 'var(--surface-alt)',
                      border: '1px solid var(--border-subtle)',
                    }}
                  >
                    <div style={{ fontWeight: 700, marginBottom: 4 }}>
                      {idx + 1}. {poi.name.en}
                    </div>
                    <div style={{ fontSize: '0.92rem', color: 'var(--muted)' }}>
                      {poi.segments[0]?.text.en || poi.shortFact.en}
                    </div>
                  </div>
                ))}
              </div>
            </div>
          )}

          {site.qa.length > 0 && (
            <div className="card card-pad">
              <h2 style={{ margin: '0 0 14px', fontSize: '1.25rem' }}>Visitor Q&amp;A</h2>
              <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
                {site.qa.map((item) => (
                  <div key={item.id}>
                    <div style={{ fontWeight: 700 }}>{item.question.en}</div>
                    <div style={{ color: 'var(--muted)', fontSize: '0.94rem', marginTop: 2 }}>
                      {item.answer.en}
                    </div>
                  </div>
                ))}
              </div>
            </div>
          )}
        </div>

        <div style={{ display: 'flex', flexDirection: 'column', gap: 18 }}>
          <div className="card card-pad">
            <h3 style={{ margin: '0 0 12px' }}>Visitor Info &amp; Coordinates</h3>
            <div style={{ display: 'flex', flexDirection: 'column', gap: 10, fontSize: '0.92rem' }}>
              <div style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
                <Clock size={16} color="var(--primary)" />
                <span>{site.timings || 'Open daily'}</span>
              </div>
              <div style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
                <IndianRupee size={16} color="var(--primary)" />
                <span>
                  {site.entryFeeInr.indian === 0 && site.entryFeeInr.foreigner === 0
                    ? 'Free Entry'
                    : `Indian ₹${site.entryFeeInr.indian} · Foreigner ₹${site.entryFeeInr.foreigner}`}
                </span>
              </div>
              <div style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
                <Compass size={16} color="var(--primary)" />
                <span>
                  {site.lat.toFixed(5)}, {site.lng.toFixed(5)}
                </span>
              </div>
            </div>
          </div>

          <div className="card card-pad">
            <LocationMapPicker
              lat={site.lat}
              lng={site.lng}
              radiusM={site.radiusM}
              readOnly
            />
          </div>
        </div>
      </div>
    </main>
  );
}
