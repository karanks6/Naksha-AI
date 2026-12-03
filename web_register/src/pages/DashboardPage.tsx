import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { User } from 'firebase/auth';
import { Edit3, ExternalLink, PlusCircle, QrCode, Trash2 } from 'lucide-react';
import { QrPlaqueStudio } from '../components/QrPlaqueStudio';
import { deleteUserDraft, fetchUserSubmissions } from '../services/registryApi';
import { PlaceSubmission } from '../types';

interface DashboardPageProps {
  user: User;
}

export function DashboardPage({ user }: DashboardPageProps) {
  const [items, setItems] = useState<PlaceSubmission[]>([]);
  const [loading, setLoading] = useState(true);
  const [selectedForQr, setSelectedForQr] = useState<PlaceSubmission | null>(null);
  const [error, setError] = useState('');

  async function load() {
    setLoading(true);
    try {
      const list = await fetchUserSubmissions(user.uid);
      setItems(list);
      setSelectedForQr((prev) => prev ?? list[0] ?? null);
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
      setItems((prev) => prev.filter((x) => x.id !== item.id));
      if (selectedForQr?.id === item.id) setSelectedForQr(null);
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Could not delete submission.');
    }
  }

  return (
    <main className="container" style={{ paddingTop: 28, paddingBottom: 64 }}>
      <div
        className="no-print"
        style={{
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          gap: 16,
          flexWrap: 'wrap',
          marginBottom: 22,
        }}
      >
        <div>
          <h1 style={{ margin: 0, fontSize: '1.75rem' }}>My Registered Places</h1>
          <p style={{ margin: '4px 0 0', color: 'var(--muted)', fontSize: '0.92rem' }}>
            Submit heritage sites, read Admin feedback, and download your QR signboard plaques.
          </p>
        </div>
        <Link to="/submit" className="btn btn-primary">
          <PlusCircle size={17} /> Register New Place
        </Link>
      </div>

      {error && (
        <div className="alert alert-error no-print" style={{ marginBottom: 16 }}>
          {error}
        </div>
      )}

      {loading ? (
        <div className="card card-pad" style={{ color: 'var(--muted)' }}>
          Loading your submissions...
        </div>
      ) : items.length === 0 ? (
        <div className="card card-pad" style={{ textAlign: 'center', padding: '42px 24px' }}>
          <h3 style={{ margin: '0 0 8px' }}>No places submitted yet</h3>
          <p style={{ margin: '0 0 18px', color: 'var(--muted)' }}>
            Add coordinates, photos, and historical notes for a local monument or temple to
            generate its Naksha AI QR code.
          </p>
          <Link to="/submit" className="btn btn-primary">
            <PlusCircle size={16} /> Add First Heritage Place
          </Link>
        </div>
      ) : (
        <div className="split-panel">
          <div className="no-print" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
            {items.map((item) => (
              <div
                key={item.id}
                className="card card-pad"
                style={{
                  borderColor:
                    selectedForQr?.id === item.id ? 'var(--primary)' : 'var(--border)',
                }}
              >
                <div
                  style={{
                    display: 'flex',
                    justifyContent: 'space-between',
                    alignItems: 'flex-start',
                    gap: 12,
                  }}
                >
                  <div>
                    <div style={{ display: 'flex', gap: 8, alignItems: 'center', marginBottom: 6 }}>
                      <span className={`badge badge-${item.status}`}>
                        {item.status.replace('_', ' ')}
                      </span>
                      <span style={{ fontSize: '0.78rem', color: 'var(--muted)' }}>
                        v{item.version} · {item.slug}
                      </span>
                    </div>
                    <h3 style={{ margin: '0 0 4px', fontSize: '1.12rem' }}>{item.name.en}</h3>
                    <div style={{ fontSize: '0.86rem', color: 'var(--muted)' }}>
                      {item.city}, {item.state} · {item.lat.toFixed(4)}, {item.lng.toFixed(4)}
                    </div>
                  </div>
                  {item.thumbnail && (
                    <img
                      src={item.thumbnail}
                      alt={item.name.en}
                      style={{
                        width: 72,
                        height: 72,
                        borderRadius: 10,
                        objectFit: 'cover',
                        flexShrink: 0,
                      }}
                    />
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
                    style={{ marginTop: 12 }}
                  >
                    <strong>Admin note:</strong> {item.reviewNote}
                  </div>
                )}

                <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', marginTop: 14 }}>
                  <Link to={`/submit/${item.id}`} className="btn btn-outline btn-sm">
                    <Edit3 size={14} /> {item.status === 'approved' ? 'Propose Update' : 'Edit'}
                  </Link>
                  <button
                    type="button"
                    className="btn btn-tonal btn-sm"
                    onClick={() => setSelectedForQr(item)}
                  >
                    <QrCode size={14} /> QR Plaque
                  </button>
                  {item.status === 'approved' && (
                    <Link to={`/s/${item.slug}`} className="btn btn-outline btn-sm">
                      <ExternalLink size={14} /> Public Page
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
              </div>
            ))}
          </div>

          <div>
            {selectedForQr && (
              <QrPlaqueStudio
                title={selectedForQr.name.en}
                city={selectedForQr.city}
                stateName={selectedForQr.state}
                slug={selectedForQr.slug}
                status={selectedForQr.status}
              />
            )}
          </div>
        </div>
      )}
    </main>
  );
}
