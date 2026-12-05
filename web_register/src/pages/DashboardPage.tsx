import { useEffect, useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import { User } from 'firebase/auth';
import {
  Compass,
  Edit3,
  ExternalLink,
  MapPin,
  PlusCircle,
  QrCode,
  Trash2,
} from 'lucide-react';
import { QrPlaqueStudio } from '../components/QrPlaqueStudio';
import { deleteUserDraft, fetchUserSubmissions } from '../services/registryApi';
import { PlaceSubmission } from '../types';

interface DashboardPageProps {
  user: User;
}

type DashboardFilter = 'all' | 'approved' | 'pending' | 'action' | 'draft';

export function DashboardPage({ user }: DashboardPageProps) {
  const [items, setItems] = useState<PlaceSubmission[]>([]);
  const [loading, setLoading] = useState(true);
  const [filter, setFilter] = useState<DashboardFilter>('all');
  const [selectedForQr, setSelectedForQr] = useState<PlaceSubmission | null>(null);
  const [error, setError] = useState('');

  async function load() {
    setLoading(true);
    try {
      const list = await fetchUserSubmissions(user.uid);
      setItems(list);
      setSelectedForQr((prev) => {
        if (prev?.id) {
          const updated = list.find((x) => x.id === prev.id);
          if (updated) return updated;
        }
        return list[0] ?? null;
      });
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Failed to load submissions.');
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    void load();
  }, [user.uid]);

  async function handleDelete(item: PlaceSubmission) {
    if (!item.id) return;
    if (!window.confirm(`Delete "${item.name.en}" permanently?`)) return;
    try {
      await deleteUserDraft(item.id, item.slug);
      const remaining = items.filter((x) => x.id !== item.id);
      setItems(remaining);
      if (selectedForQr?.id === item.id) {
        setSelectedForQr(remaining[0] ?? null);
      }
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Could not delete submission.');
    }
  }

  const stats = useMemo(() => {
    const approved = items.filter((x) => x.status === 'approved').length;
    const inReview = items.filter(
      (x) => x.status === 'pending' || x.status === 'draft'
    ).length;
    const actionNeeded = items.filter(
      (x) => x.status === 'changes_requested' || x.status === 'rejected'
    ).length;
    return { total: items.length, approved, inReview, actionNeeded };
  }, [items]);

  const filteredItems = useMemo(() => {
    if (filter === 'all') return items;
    if (filter === 'approved') return items.filter((x) => x.status === 'approved');
    if (filter === 'pending') return items.filter((x) => x.status === 'pending');
    if (filter === 'draft') return items.filter((x) => x.status === 'draft');
    return items.filter(
      (x) => x.status === 'changes_requested' || x.status === 'rejected'
    );
  }, [items, filter]);

  const activeQr =
    selectedForQr && filteredItems.some((x) => x.id === selectedForQr.id)
      ? selectedForQr
      : filteredItems[0] ?? selectedForQr;

  return (
    <main className="container" style={{ paddingTop: 32, paddingBottom: 72 }}>
      {/* Editorial Masthead */}
      <div
        className="no-print reveal"
        style={{
          display: 'flex',
          alignItems: 'flex-end',
          justifyContent: 'space-between',
          gap: 18,
          flexWrap: 'wrap',
          paddingBottom: 22,
          marginBottom: 24,
          borderBottom: '1px solid var(--border)',
        }}
      >
        <div>
          <span className="eyebrow" style={{ marginBottom: 10 }}>
            <Compass size={13} /> CONTRIBUTOR FOLIO · REGISTERED AUTHORITY SITES
          </span>
          <h1
            className="serif-heading"
            style={{ margin: 0, fontSize: 'clamp(2rem, 4vw, 2.75rem)' }}
          >
            My Registered <em>Places</em>
          </h1>
          <p
            style={{
              margin: '6px 0 0',
              color: 'var(--muted)',
              fontSize: '0.94rem',
              maxWidth: 620,
            }}
          >
            Track Admin moderation decisions, refine coordinates or photos, and export
            signboard-ready QR plaques for field installation.
          </p>
        </div>

        <Link to="/submit" className="btn btn-primary">
          <PlusCircle size={17} /> Register New Place
        </Link>
      </div>

      {/* Archival Metric Strip */}
      <section
        className="stat-strip no-print reveal-1"
        style={{ marginBottom: 22 }}
        aria-label="Submission portfolio summary"
      >
        <div className="card" style={{ padding: '16px 18px' }}>
          <div className="mono" style={{ fontSize: '0.7rem', color: 'var(--muted)' }}>
            01 // TOTAL DOSSIERS
          </div>
          <div
            className="serif-heading"
            style={{ fontSize: '2.1rem', marginTop: 4, color: 'var(--ink)' }}
          >
            {stats.total}
          </div>
        </div>
        <div className="card" style={{ padding: '16px 18px' }}>
          <div className="mono" style={{ fontSize: '0.7rem', color: 'var(--ok)' }}>
            02 // LIVE ON APP
          </div>
          <div
            className="serif-heading"
            style={{ fontSize: '2.1rem', marginTop: 4, color: 'var(--ok)' }}
          >
            {stats.approved}
          </div>
        </div>
        <div className="card" style={{ padding: '16px 18px' }}>
          <div className="mono" style={{ fontSize: '0.7rem', color: 'var(--warn)' }}>
            03 // REVIEW &amp; DRAFTS
          </div>
          <div
            className="serif-heading"
            style={{ fontSize: '2.1rem', marginTop: 4, color: 'var(--ink)' }}
          >
            {stats.inReview}
          </div>
        </div>
        <div
          className="card"
          style={{
            padding: '16px 18px',
            borderColor:
              stats.actionNeeded > 0 ? 'rgba(166, 58, 20, 0.38)' : 'var(--border)',
          }}
        >
          <div
            className="mono"
            style={{
              fontSize: '0.7rem',
              color: stats.actionNeeded > 0 ? 'var(--accent)' : 'var(--muted)',
            }}
          >
            04 // ACTION NEEDED
          </div>
          <div
            className="serif-heading"
            style={{
              fontSize: '2.1rem',
              marginTop: 4,
              color: stats.actionNeeded > 0 ? 'var(--accent)' : 'var(--ink)',
            }}
          >
            {stats.actionNeeded}
          </div>
        </div>
      </section>

      {error && (
        <div className="alert alert-error no-print" style={{ marginBottom: 18 }}>
          {error}
        </div>
      )}

      {loading ? (
        <div className="card card-pad" style={{ color: 'var(--muted)' }}>
          Loading your heritage registry dossiers...
        </div>
      ) : items.length === 0 ? (
        <div
          className="card card-pad reveal-2"
          style={{
            textAlign: 'center',
            padding: '54px 24px',
            borderStyle: 'dashed',
          }}
        >
          <div
            style={{
              width: 52,
              height: 52,
              borderRadius: 14,
              background: 'var(--primary-soft)',
              color: 'var(--primary)',
              display: 'inline-flex',
              alignItems: 'center',
              justifyContent: 'center',
              marginBottom: 14,
            }}
          >
            <Compass size={26} />
          </div>
          <h2 className="serif-heading" style={{ margin: '0 0 8px', fontSize: '1.8rem' }}>
            Begin your first monument <em>dossier</em>
          </h2>
          <p
            style={{
              margin: '0 auto 22px',
              color: 'var(--muted)',
              maxWidth: 500,
              fontSize: '0.93rem',
            }}
          >
            Add exact GPS coordinates, monument photography, and curated historical notes.
            Once an Admin approves it, your signboard QR opens live in Naksha AI.
          </p>
          <Link to="/submit" className="btn btn-primary">
            <PlusCircle size={16} /> Add First Heritage Place
          </Link>
        </div>
      ) : (
        <>
          {/* Filter Bar */}
          <div
            className="no-print reveal-2"
            style={{
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              gap: 12,
              flexWrap: 'wrap',
              marginBottom: 18,
            }}
          >
            <div className="pill-bar" role="tablist" aria-label="Filter submissions">
              {(
                [
                  { key: 'all', label: `All (${items.length})` },
                  { key: 'approved', label: 'Approved' },
                  { key: 'pending', label: 'Pending Review' },
                  { key: 'action', label: 'Action Needed' },
                  { key: 'draft', label: 'Drafts' },
                ] as const
              ).map((tab) => (
                <button
                  key={tab.key}
                  type="button"
                  role="tab"
                  aria-selected={filter === tab.key}
                  className={`pill-tab ${filter === tab.key ? 'active' : ''}`}
                  onClick={() => setFilter(tab.key)}
                >
                  {tab.label}
                </button>
              ))}
            </div>
            <span className="mono" style={{ fontSize: '0.75rem', color: 'var(--muted)' }}>
              Showing {filteredItems.length} of {items.length} dossiers
            </span>
          </div>

          {filteredItems.length === 0 ? (
            <div className="card card-pad" style={{ color: 'var(--muted)' }}>
              No dossiers match this status filter right now.
            </div>
          ) : (
            <div className="split-panel reveal-3">
              {/* Left Column: Submission Dossiers */}
              <div
                className="no-print"
                style={{ display: 'flex', flexDirection: 'column', gap: 14 }}
              >
                {filteredItems.map((item) => {
                  const isInspected = activeQr?.id === item.id;
                  return (
                    <article
                      key={item.id}
                      className="card card-pad card-interactive"
                      style={{
                        borderColor: isInspected ? 'var(--primary)' : 'var(--border)',
                        boxShadow: isInspected
                          ? '0 0 0 1px var(--primary), var(--shadow-sm)'
                          : undefined,
                      }}
                    >
                      <div
                        style={{
                          display: 'flex',
                          justifyContent: 'space-between',
                          alignItems: 'flex-start',
                          gap: 14,
                        }}
                      >
                        <div style={{ minWidth: 0, flex: 1 }}>
                          <div
                            style={{
                              display: 'flex',
                              gap: 8,
                              alignItems: 'center',
                              flexWrap: 'wrap',
                              marginBottom: 8,
                            }}
                          >
                            <span className={`badge badge-${item.status}`}>
                              {item.status.replace('_', ' ')}
                            </span>
                            <span
                              className="mono"
                              style={{ fontSize: '0.72rem', color: 'var(--muted)' }}
                            >
                              v{item.version} · /s/{item.slug}
                            </span>
                            {isInspected && (
                              <span
                                className="mono"
                                style={{
                                  fontSize: '0.68rem',
                                  color: 'var(--primary)',
                                  fontWeight: 600,
                                }}
                              >
                                ● ACTIVE PLAQUE
                              </span>
                            )}
                          </div>

                          <h3
                            className="serif-heading"
                            style={{
                              margin: '0 0 5px',
                              fontSize: '1.42rem',
                              lineHeight: 1.15,
                            }}
                          >
                            {item.name.en}
                          </h3>

                          <div
                            style={{
                              display: 'flex',
                              alignItems: 'center',
                              gap: 6,
                              fontSize: '0.86rem',
                              color: 'var(--ink-body)',
                              flexWrap: 'wrap',
                            }}
                          >
                            <MapPin size={13} color="var(--primary)" />
                            <span>
                              {item.city}, {item.state}
                            </span>
                            <span style={{ color: 'var(--border)' }}>|</span>
                            <span
                              className="mono"
                              style={{ fontSize: '0.74rem', color: 'var(--muted)' }}
                            >
                              {item.lat.toFixed(4)}°, {item.lng.toFixed(4)}°
                            </span>
                          </div>

                          <div
                            className="mono"
                            style={{
                              marginTop: 8,
                              fontSize: '0.72rem',
                              color: 'var(--muted)',
                            }}
                          >
                            {item.type.toUpperCase()} · {item.photos.length} photos ·{' '}
                            {item.pois.length} stops · {item.qa.length} FAQ
                          </div>
                        </div>

                        {item.thumbnail ? (
                          <img
                            src={item.thumbnail}
                            alt={item.name.en}
                            style={{
                              width: 84,
                              height: 84,
                              borderRadius: 12,
                              objectFit: 'cover',
                              border: '1px solid var(--border)',
                              flexShrink: 0,
                            }}
                          />
                        ) : (
                          <div
                            aria-hidden="true"
                            style={{
                              width: 84,
                              height: 84,
                              borderRadius: 12,
                              background: 'var(--surface-alt)',
                              border: '1px solid var(--border)',
                              display: 'flex',
                              alignItems: 'center',
                              justifyContent: 'center',
                              flexShrink: 0,
                              color: 'var(--muted)',
                            }}
                          >
                            <Compass size={22} />
                          </div>
                        )}
                      </div>

                      {item.reviewNote && (
                        <div
                          className={`alert ${
                            item.status === 'rejected'
                              ? 'alert-error'
                              : item.status === 'approved'
                              ? 'alert-ok'
                              : 'alert-warn'
                          }`}
                          style={{ marginTop: 14 }}
                        >
                          <strong className="mono" style={{ fontSize: '0.74rem' }}>
                            CURATOR NOTE:
                          </strong>{' '}
                          {item.reviewNote}
                        </div>
                      )}

                      <div
                        style={{
                          display: 'flex',
                          gap: 8,
                          flexWrap: 'wrap',
                          marginTop: 16,
                          paddingTop: 14,
                          borderTop: '1px solid var(--border-subtle)',
                        }}
                      >
                        <Link to={`/submit/${item.id}`} className="btn btn-outline btn-sm">
                          <Edit3 size={14} />{' '}
                          {item.status === 'approved' ? 'Propose Update' : 'Edit Dossier'}
                        </Link>
                        <button
                          type="button"
                          className={`btn btn-sm ${
                            isInspected ? 'btn-primary' : 'btn-tonal'
                          }`}
                          onClick={() => setSelectedForQr(item)}
                        >
                          <QrCode size={14} />{' '}
                          {isInspected ? 'Inspecting Plaque' : 'QR Plaque'}
                        </button>
                        {item.status === 'approved' && (
                          <Link
                            to={`/s/${item.slug}`}
                            className="btn btn-outline btn-sm"
                          >
                            <ExternalLink size={14} /> Public Exhibit
                          </Link>
                        )}
                        {(item.status === 'draft' || item.status === 'rejected') && (
                          <button
                            type="button"
                            className="btn btn-danger btn-sm"
                            onClick={() => void handleDelete(item)}
                          >
                            <Trash2 size={14} /> Delete
                          </button>
                        )}
                      </div>
                    </article>
                  );
                })}
              </div>

              {/* Right Column: Live Signboard Proof Studio */}
              <div>
                {activeQr && (
                  <QrPlaqueStudio
                    title={activeQr.name.en}
                    city={activeQr.city}
                    stateName={activeQr.state}
                    slug={activeQr.slug}
                    status={activeQr.status}
                  />
                )}
              </div>
            </div>
          )}
        </>
      )}
    </main>
  );
}
