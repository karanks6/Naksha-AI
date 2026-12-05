import { useEffect, useState } from 'react';
import { Link, useParams } from 'react-router-dom';
import {
  Clock,
  Compass,
  IndianRupee,
  MapPin,
  ShieldCheck,
  Smartphone,
} from 'lucide-react';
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
        <div className="card card-pad">Loading heritage exhibition dossier...</div>
      </main>
    );
  }

  if (!site) {
    return (
      <main className="container" style={{ paddingTop: 42 }}>
        <div
          className="card card-pad reveal"
          style={{ maxWidth: 580, margin: '0 auto', textAlign: 'center', padding: '44px 28px' }}
        >
          <span className="badge badge-pending" style={{ marginBottom: 12 }}>
            Pending Verification or Unavailable
          </span>
          <h1 className="serif-heading" style={{ margin: '0 0 10px', fontSize: '2.1rem' }}>
            This heritage guide is not live yet.
          </h1>
          <p style={{ color: 'var(--muted)', marginBottom: 22 }}>
            The QR record <code className="mono">{slug}</code> is awaiting Admin review or has not
            been published to the public Naksha AI registry.
          </p>
          <Link to="/" className="btn btn-primary">
            Explore Verified Archive
          </Link>
        </div>
      </main>
    );
  }

  const deepLink = `naksha://site/${site.slug}`;

  return (
    <main className="container" style={{ paddingTop: 28, paddingBottom: 42 }}>
      {/* Mobile Companion Handoff Banner */}
      <div
        className="card card-pad reveal"
        style={{
          marginBottom: 22,
          background: 'var(--primary-deep)',
          color: '#FDFCF9',
          border: '1px solid #0B1F1B',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          gap: 16,
          flexWrap: 'wrap',
        }}
      >
        <div>
          <div className="mono" style={{ fontSize: '0.7rem', color: '#A7CBC3', letterSpacing: '0.1em' }}>
            HANDS-FREE AUDIO COMPANION
          </div>
          <div style={{ fontSize: '1.06rem', fontWeight: 700, marginTop: 2 }}>
            Launch guided walking audio &amp; voice Q&amp;A inside Naksha AI
          </div>
        </div>
        <a
          href={deepLink}
          className="btn"
          style={{ background: '#FDFCF9', color: '#102A25' }}
        >
          <Smartphone size={17} /> Open in Naksha AI App
        </a>
      </div>

      <div className="split-panel reveal-1">
        <div style={{ display: 'flex', flexDirection: 'column', gap: 20 }}>
          <article className="card" style={{ overflow: 'hidden' }}>
            {site.thumbnail && (
              <div style={{ position: 'relative', maxHeight: 380, overflow: 'hidden' }}>
                <img
                  src={site.thumbnail}
                  alt={site.name.en}
                  style={{ width: '100%', height: 340, objectFit: 'cover', display: 'block' }}
                />
                {site.imageAttribution && (
                  <div
                    className="mono"
                    style={{
                      position: 'absolute',
                      right: 12,
                      bottom: 12,
                      padding: '4px 10px',
                      borderRadius: 999,
                      background: 'rgba(27, 28, 25, 0.78)',
                      color: '#FDFCF9',
                      fontSize: '0.68rem',
                    }}
                  >
                    {site.imageAttribution}
                  </div>
                )}
              </div>
            )}

            <div className="card-pad">
              <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', marginBottom: 12 }}>
                <span className="badge badge-approved">
                  <ShieldCheck size={12} /> Verified · v{site.version}
                </span>
                {site.unesco && <span className="badge badge-pending">UNESCO Heritage</span>}
                <span className="badge badge-draft">{site.type}</span>
              </div>

              <h1 className="serif-heading" style={{ margin: '0 0 8px', fontSize: 'clamp(2rem, 3.8vw, 2.85rem)' }}>
                {site.name.en}
              </h1>

              {Object.entries(site.name)
                .filter(([k, v]) => k !== 'en' && v)
                .map(([k, v]) => (
                  <div
                    key={k}
                    style={{
                      color: 'var(--primary)',
                      fontWeight: 700,
                      fontSize: '1.08rem',
                      marginBottom: 4,
                    }}
                  >
                    {v}
                  </div>
                ))}

              <div
                style={{
                  color: 'var(--muted)',
                  display: 'flex',
                  alignItems: 'center',
                  gap: 6,
                  marginTop: 6,
                  marginBottom: 18,
                  fontSize: '0.92rem',
                }}
              >
                <MapPin size={15} /> {site.city}, {site.state}
                {site.organization ? ` · Curated by ${site.organization}` : ''}
              </div>

              <p
                style={{
                  margin: 0,
                  fontSize: '1.03rem',
                  color: 'var(--ink-body)',
                  lineHeight: 1.72,
                }}
              >
                {site.summary.en}
              </p>
            </div>
          </article>

          {site.pois.length > 0 && (
            <section className="card card-pad">
              <div style={{ marginBottom: 16 }}>
                <span className="mono" style={{ fontSize: '0.7rem', color: 'var(--primary)', letterSpacing: '0.09em' }}>
                  WALKING TRAIL ITINERARY
                </span>
                <h2 className="serif-heading" style={{ margin: '2px 0 0', fontSize: '1.75rem' }}>
                  Guided Audio Tour Stops ({site.pois.length})
                </h2>
              </div>

              <div className="timeline">
                {site.pois.map((poi, idx) => (
                  <div key={poi.id} className="timeline-item">
                    <span className="timeline-dot">{idx + 1}</span>
                    <div
                      style={{
                        padding: 16,
                        borderRadius: 12,
                        background: 'var(--surface-alt)',
                        border: '1px solid var(--border-subtle)',
                      }}
                    >
                      <div style={{ fontWeight: 700, fontSize: '1.02rem', marginBottom: 4 }}>
                        {poi.name.en}
                      </div>
                      <div style={{ fontSize: '0.92rem', color: 'var(--ink-body)', lineHeight: 1.6 }}>
                        {poi.segments[0]?.text.en || poi.shortFact.en}
                      </div>
                    </div>
                  </div>
                ))}
              </div>
            </section>
          )}

          {site.qa.length > 0 && (
            <section className="card card-pad">
              <div style={{ marginBottom: 14 }}>
                <span className="mono" style={{ fontSize: '0.7rem', color: 'var(--primary)', letterSpacing: '0.09em' }}>
                  VISITOR REFERENCE
                </span>
                <h2 className="serif-heading" style={{ margin: '2px 0 0', fontSize: '1.75rem' }}>
                  Frequently Asked Questions
                </h2>
              </div>

              <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
                {site.qa.map((item) => (
                  <div
                    key={item.id}
                    style={{
                      paddingBottom: 12,
                      borderBottom: '1px solid var(--border-subtle)',
                    }}
                  >
                    <div style={{ fontWeight: 700, color: 'var(--ink)' }}>
                      {item.question.en}
                    </div>
                    <div style={{ color: 'var(--ink-body)', fontSize: '0.92rem', marginTop: 4 }}>
                      {item.answer.en}
                    </div>
                  </div>
                ))}
              </div>
            </section>
          )}
        </div>

        <aside className="sticky-col" style={{ display: 'flex', flexDirection: 'column', gap: 18 }}>
          <div className="card card-pad">
            <div className="mono" style={{ fontSize: '0.7rem', color: 'var(--muted)', letterSpacing: '0.08em', marginBottom: 10 }}>
              GALLERY PLACARD SPECIFICATIONS
            </div>
            <div style={{ display: 'flex', flexDirection: 'column', gap: 12, fontSize: '0.9rem' }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', gap: 8, borderBottom: '1px solid var(--border-subtle)', paddingBottom: 8 }}>
                <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6, color: 'var(--muted)' }}>
                  <Clock size={15} color="var(--primary)" /> Timings
                </span>
                <strong>{site.timings || 'Open daily'}</strong>
              </div>
              <div style={{ display: 'flex', justifyContent: 'space-between', gap: 8, borderBottom: '1px solid var(--border-subtle)', paddingBottom: 8 }}>
                <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6, color: 'var(--muted)' }}>
                  <IndianRupee size={15} color="var(--primary)" /> Admission
                </span>
                <strong>
                  {site.entryFeeInr.indian === 0 && site.entryFeeInr.foreigner === 0
                    ? 'Free Entry'
                    : `₹${site.entryFeeInr.indian} / ₹${site.entryFeeInr.foreigner}`}
                </strong>
              </div>
              <div style={{ display: 'flex', justifyContent: 'space-between', gap: 8, borderBottom: '1px solid var(--border-subtle)', paddingBottom: 8 }}>
                <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6, color: 'var(--muted)' }}>
                  <Compass size={15} color="var(--primary)" /> Coordinates
                </span>
                <span className="mono" style={{ fontSize: '0.8rem', fontWeight: 600 }}>
                  {site.lat.toFixed(5)}, {site.lng.toFixed(5)}
                </span>
              </div>
              <div style={{ display: 'flex', justifyContent: 'space-between', gap: 8 }}>
                <span style={{ color: 'var(--muted)' }}>Registry ID</span>
                <span className="mono" style={{ fontSize: '0.78rem', color: 'var(--primary)' }}>
                  {site.slug}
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
        </aside>
      </div>
    </main>
  );
}
