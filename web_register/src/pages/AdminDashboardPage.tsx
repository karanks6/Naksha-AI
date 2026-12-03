import { useEffect, useState } from 'react';
import { User } from 'firebase/auth';
import {
  CheckCircle2,
  EyeOff,
  RotateCcw,
  Sparkles,
  XCircle,
} from 'lucide-react';
import { LocationMapPicker } from '../components/LocationMapPicker';
import { QrPlaqueStudio } from '../components/QrPlaqueStudio';
import {
  ADMIN_GEMINI_STORAGE_KEY,
  generateHeritageDraftWithGemini,
} from '../services/geminiDraft';
import {
  adminRejectOrRequestChanges,
  adminSaveAndPublishSubmission,
  adminUnpublishSite,
  fetchAdminSubmissions,
  fetchAuditLogs,
} from '../services/registryApi';
import {
  AuditLogEntry,
  PlaceSubmission,
  SiteCategory,
  SubmissionStatus,
} from '../types';

interface AdminDashboardPageProps {
  user: User;
}

export function AdminDashboardPage({ user }: AdminDashboardPageProps) {
  const [filter, setFilter] = useState<SubmissionStatus | 'all' | 'audit'>('pending');
  const [items, setItems] = useState<PlaceSubmission[]>([]);
  const [logs, setLogs] = useState<AuditLogEntry[]>([]);
  const [selected, setSelected] = useState<PlaceSubmission | null>(null);
  const [reviewNote, setReviewNote] = useState('');
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ kind: 'ok' | 'error'; text: string } | null>(
    null
  );

  const [geminiKey, setGeminiKey] = useState(
    () => localStorage.getItem(ADMIN_GEMINI_STORAGE_KEY) ?? ''
  );
  const [generatingAi, setGeneratingAi] = useState(false);

  async function loadQueue(activeFilter = filter) {
    setLoading(true);
    setMessage(null);
    try {
      if (activeFilter === 'audit') {
        const auditList = await fetchAuditLogs();
        setLogs(auditList);
      } else {
        const list = await fetchAdminSubmissions(activeFilter);
        setItems(list);
        setSelected(list[0] ? structuredClone(list[0]) : null);
        setReviewNote(list[0]?.reviewNote ?? '');
      }
    } catch (e) {
      setMessage({
        kind: 'error',
        text: e instanceof Error ? e.message : 'Failed to load moderation queue.',
      });
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    void loadQueue(filter);
  }, [filter]);

  function selectItem(item: PlaceSubmission) {
    setSelected(structuredClone(item));
    setReviewNote(item.reviewNote ?? '');
    setMessage(null);
  }

  async function handlePublish() {
    if (!selected) return;
    setBusy(true);
    setMessage(null);
    try {
      const nextVer = await adminSaveAndPublishSubmission(user, selected, reviewNote);
      setMessage({
        kind: 'ok',
        text: `Published "${selected.name.en}" live (v${nextVer}). Visitors scanning QR "${selected.slug}" in Naksha AI can access it immediately.`,
      });
      await loadQueue(filter);
    } catch (e) {
      setMessage({
        kind: 'error',
        text: e instanceof Error ? e.message : 'Failed to publish site.',
      });
    } finally {
      setBusy(false);
    }
  }

  async function handleDecision(decision: 'changes_requested' | 'rejected') {
    if (!selected) return;
    setBusy(true);
    setMessage(null);
    try {
      await adminRejectOrRequestChanges(user, selected, decision, reviewNote);
      setMessage({
        kind: 'ok',
        text:
          decision === 'changes_requested'
            ? `Returned "${selected.name.en}" to submitter with change instructions.`
            : `Rejected "${selected.name.en}".`,
      });
      await loadQueue(filter);
    } catch (e) {
      setMessage({
        kind: 'error',
        text: e instanceof Error ? e.message : 'Decision update failed.',
      });
    } finally {
      setBusy(false);
    }
  }

  async function handleUnpublish() {
    if (!selected) return;
    if (!window.confirm(`Remove "${selected.name.en}" from live mobile directory?`)) return;
    setBusy(true);
    try {
      await adminUnpublishSite(user, selected, reviewNote);
      setMessage({ kind: 'ok', text: `Unpublished "${selected.name.en}".` });
      await loadQueue(filter);
    } catch (e) {
      setMessage({
        kind: 'error',
        text: e instanceof Error ? e.message : 'Could not unpublish site.',
      });
    } finally {
      setBusy(false);
    }
  }

  async function handleGeminiAiDraft() {
    if (!selected) return;
    localStorage.setItem(ADMIN_GEMINI_STORAGE_KEY, geminiKey.trim());
    setGeneratingAi(true);
    setMessage(null);
    try {
      const draft = await generateHeritageDraftWithGemini(geminiKey, selected);
      setSelected((prev) =>
        prev
          ? {
              ...prev,
              name: {
                ...prev.name,
                ...(draft.nameHi ? { hi: draft.nameHi } : {}),
                ...(draft.nameTa ? { ta: draft.nameTa } : {}),
              },
              summary: {
                ...prev.summary,
                en: draft.summaryEn,
                ...(draft.summaryHi ? { hi: draft.summaryHi } : {}),
                ...(draft.summaryTa ? { ta: draft.summaryTa } : {}),
              },
              pois: prev.pois.length > 0 ? prev.pois : draft.pois,
              qa: prev.qa.length > 0 ? prev.qa : draft.qa,
            }
          : prev
      );
      setMessage({
        kind: 'ok',
        text: 'Gemini generated refined English summary, Hindi/Tamil translations, 3 walking stops, and 3 Q&As! Review/edit fields below before publishing.',
      });
    } catch (e) {
      setMessage({
        kind: 'error',
        text: e instanceof Error ? e.message : 'Gemini draft generation failed.',
      });
    } finally {
      setGeneratingAi(false);
    }
  }

  const tabs: { key: typeof filter; label: string }[] = [
    { key: 'pending', label: 'Pending Review' },
    { key: 'changes_requested', label: 'Changes Requested' },
    { key: 'approved', label: 'Approved Live' },
    { key: 'rejected', label: 'Rejected' },
    { key: 'all', label: 'All' },
    { key: 'audit', label: 'Audit Trail' },
  ];

  return (
    <main className="container" style={{ paddingTop: 28, paddingBottom: 72 }}>
      <div style={{ marginBottom: 18 }}>
        <span className="brand-sub" style={{ color: 'var(--accent)' }}>
          ADMIN MODERATION &amp; PUBLISHING CONSOLE
        </span>
        <h1 style={{ margin: '4px 0 0', fontSize: '1.75rem' }}>
          Review, Edit &amp; Publish Heritage Sites
        </h1>
      </div>

      <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', marginBottom: 20 }}>
        {tabs.map((tab) => (
          <button
            key={tab.key}
            type="button"
            className={`btn btn-sm ${filter === tab.key ? 'btn-primary' : 'btn-outline'}`}
            onClick={() => setFilter(tab.key)}
          >
            {tab.label}
          </button>
        ))}
      </div>

      {message && (
        <div
          className={`alert ${message.kind === 'ok' ? 'alert-ok' : 'alert-error'}`}
          style={{ marginBottom: 18 }}
        >
          {message.text}
        </div>
      )}

      {loading ? (
        <div className="card card-pad">Loading queue...</div>
      ) : filter === 'audit' ? (
        <div className="card card-pad" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
          {logs.length === 0 ? (
            <div style={{ color: 'var(--muted)' }}>No admin actions recorded yet.</div>
          ) : (
            logs.map((entry) => (
              <div
                key={entry.id}
                style={{
                  padding: 12,
                  borderBottom: '1px solid var(--border-subtle)',
                  display: 'flex',
                  justifyContent: 'space-between',
                  gap: 12,
                  flexWrap: 'wrap',
                }}
              >
                <div>
                  <span className={`badge badge-${entry.action === 'edited' ? 'approved' : entry.action}`}>
                    {entry.action}
                  </span>{' '}
                  <strong>{entry.slug}</strong>
                  {entry.note && (
                    <div style={{ fontSize: '0.86rem', color: 'var(--muted)', marginTop: 4 }}>
                      {entry.note}
                    </div>
                  )}
                </div>
                <div style={{ fontSize: '0.8rem', color: 'var(--muted)' }}>
                  By {entry.actorName || entry.actorUid}
                </div>
              </div>
            ))
          )}
        </div>
      ) : items.length === 0 ? (
        <div className="card card-pad" style={{ color: 'var(--muted)' }}>
          No submissions in this queue right now.
        </div>
      ) : (
        <div className="split-panel">
          <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
            {items.map((item) => (
              <button
                key={item.id}
                type="button"
                className="card card-pad"
                style={{
                  textAlign: 'left',
                  cursor: 'pointer',
                  borderColor:
                    selected?.id === item.id ? 'var(--primary)' : 'var(--border)',
                  background:
                    selected?.id === item.id ? 'var(--primary-soft)' : 'var(--surface)',
                }}
                onClick={() => selectItem(item)}
              >
                <div
                  style={{
                    display: 'flex',
                    justifyContent: 'space-between',
                    gap: 10,
                    alignItems: 'center',
                  }}
                >
                  <div>
                    <div style={{ display: 'flex', gap: 8, alignItems: 'center', marginBottom: 4 }}>
                      <span className={`badge badge-${item.status}`}>{item.status}</span>
                      <span style={{ fontSize: '0.76rem', color: 'var(--muted)' }}>
                        v{item.version}
                      </span>
                    </div>
                    <div style={{ fontWeight: 700, fontSize: '1.04rem' }}>{item.name.en}</div>
                    <div style={{ fontSize: '0.84rem', color: 'var(--muted)' }}>
                      {item.city}, {item.state} · By {item.submitterName}
                    </div>
                  </div>
                  {item.thumbnail && (
                    <img
                      src={item.thumbnail}
                      alt={item.name.en}
                      style={{
                        width: 60,
                        height: 60,
                        borderRadius: 9,
                        objectFit: 'cover',
                        flexShrink: 0,
                      }}
                    />
                  )}
                </div>
              </button>
            ))}
          </div>

          {selected && (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 16 }}>
              <div className="card card-pad">
                <div
                  style={{
                    display: 'flex',
                    justifyContent: 'space-between',
                    alignItems: 'center',
                    flexWrap: 'wrap',
                    gap: 10,
                    marginBottom: 14,
                  }}
                >
                  <h2 style={{ margin: 0, fontSize: '1.25rem' }}>Admin Inline Editor</h2>
                  <span className="field-hint">Slug: {selected.slug}</span>
                </div>

                {/* Optional Gemini AI Draft & Translate box */}
                <div
                  style={{
                    padding: 14,
                    borderRadius: 12,
                    background: 'var(--surface-alt)',
                    border: '1px solid var(--border)',
                    marginBottom: 16,
                  }}
                >
                  <div
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      gap: 6,
                      fontWeight: 700,
                      fontSize: '0.88rem',
                      marginBottom: 8,
                    }}
                  >
                    <Sparkles size={15} color="var(--primary)" /> Optional: 1-Click Gemini AI
                    Draft &amp; Translate
                  </div>
                  <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                    <input
                      type="password"
                      className="input"
                      style={{ flex: '1 1 200px' }}
                      placeholder="Paste Gemini API key (saved locally in your browser)"
                      value={geminiKey}
                      onChange={(e) => setGeminiKey(e.target.value)}
                    />
                    <button
                      type="button"
                      className="btn btn-tonal btn-sm"
                      disabled={generatingAi}
                      onClick={() => void handleGeminiAiDraft()}
                    >
                      <Sparkles size={14} />
                      {generatingAi ? 'Generating...' : 'Auto-Draft Stops, Q&A & Hi/Ta'}
                    </button>
                  </div>
                </div>

                <div className="grid-2" style={{ marginBottom: 12 }}>
                  <div>
                    <label className="field-label">English Name</label>
                    <input
                      className="input"
                      value={selected.name.en}
                      onChange={(e) =>
                        setSelected({
                          ...selected,
                          name: { ...selected.name, en: e.target.value },
                        })
                      }
                    />
                  </div>
                  <div>
                    <label className="field-label">Category</label>
                    <select
                      className="select"
                      value={selected.type}
                      onChange={(e) =>
                        setSelected({
                          ...selected,
                          type: e.target.value as SiteCategory,
                        })
                      }
                    >
                      <option value="temple">Temple</option>
                      <option value="fort">Fort</option>
                      <option value="monument">Monument</option>
                      <option value="museum">Museum</option>
                      <option value="park">Park</option>
                    </select>
                  </div>
                </div>

                <div className="grid-2" style={{ marginBottom: 12 }}>
                  <div>
                    <label className="field-label">Hindi Name (Optional)</label>
                    <input
                      className="input"
                      value={selected.name.hi ?? ''}
                      onChange={(e) =>
                        setSelected({
                          ...selected,
                          name: { ...selected.name, hi: e.target.value },
                        })
                      }
                    />
                  </div>
                  <div>
                    <label className="field-label">Tamil Name (Optional)</label>
                    <input
                      className="input"
                      value={selected.name.ta ?? ''}
                      onChange={(e) =>
                        setSelected({
                          ...selected,
                          name: { ...selected.name, ta: e.target.value },
                        })
                      }
                    />
                  </div>
                </div>

                <div className="grid-3" style={{ marginBottom: 12 }}>
                  <div>
                    <label className="field-label">City</label>
                    <input
                      className="input"
                      value={selected.city}
                      onChange={(e) => setSelected({ ...selected, city: e.target.value })}
                    />
                  </div>
                  <div>
                    <label className="field-label">State</label>
                    <input
                      className="input"
                      value={selected.state}
                      onChange={(e) => setSelected({ ...selected, state: e.target.value })}
                    />
                  </div>
                  <div>
                    <label className="field-label">Timings</label>
                    <input
                      className="input"
                      value={selected.timings}
                      onChange={(e) => setSelected({ ...selected, timings: e.target.value })}
                    />
                  </div>
                </div>

                <div className="grid-3" style={{ marginBottom: 12 }}>
                  <div>
                    <label className="field-label">Lat</label>
                    <input
                      type="number"
                      step="any"
                      className="input"
                      value={selected.lat}
                      onChange={(e) =>
                        setSelected({ ...selected, lat: Number(e.target.value) })
                      }
                    />
                  </div>
                  <div>
                    <label className="field-label">Lng</label>
                    <input
                      type="number"
                      step="any"
                      className="input"
                      value={selected.lng}
                      onChange={(e) =>
                        setSelected({ ...selected, lng: Number(e.target.value) })
                      }
                    />
                  </div>
                  <div>
                    <label className="field-label">Radius (m)</label>
                    <input
                      type="number"
                      className="input"
                      value={selected.radiusM}
                      onChange={(e) =>
                        setSelected({ ...selected, radiusM: Number(e.target.value) })
                      }
                    />
                  </div>
                </div>

                <div style={{ marginBottom: 14 }}>
                  <LocationMapPicker
                    lat={selected.lat}
                    lng={selected.lng}
                    radiusM={selected.radiusM}
                    onChange={(nextLat, nextLng) =>
                      setSelected({ ...selected, lat: nextLat, lng: nextLng })
                    }
                  />
                </div>

                <div style={{ marginBottom: 12 }}>
                  <label className="field-label">Overview (English)</label>
                  <textarea
                    className="textarea"
                    value={selected.summary.en}
                    onChange={(e) =>
                      setSelected({
                        ...selected,
                        summary: { ...selected.summary, en: e.target.value },
                      })
                    }
                  />
                </div>

                {selected.photos.length > 0 && (
                  <div style={{ marginBottom: 14 }}>
                    <label className="field-label">
                      Uploaded Photos ({selected.photos.length})
                    </label>
                    <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
                      {selected.photos.map((photo, idx) => (
                        <div
                          key={`${idx}-${photo.url.slice(0, 16)}`}
                          style={{ position: 'relative', width: 120 }}
                        >
                          <img
                            src={photo.url}
                            alt={`Submitted ${idx + 1}`}
                            style={{
                              width: 120,
                              height: 82,
                              objectFit: 'cover',
                              borderRadius: 10,
                              border: '1px solid var(--border)',
                            }}
                          />
                          <button
                            type="button"
                            title="Remove photo"
                            style={{
                              position: 'absolute',
                              top: 4,
                              right: 4,
                              width: 22,
                              height: 22,
                              borderRadius: 999,
                              border: 0,
                              background: 'rgba(0,0,0,0.75)',
                              color: '#fff',
                              cursor: 'pointer',
                            }}
                            onClick={() => {
                              const nextPhotos = selected.photos.filter((_, i) => i !== idx);
                              setSelected({
                                ...selected,
                                photos: nextPhotos,
                                thumbnail: nextPhotos[0]?.url ?? '',
                              });
                            }}
                          >
                            ×
                          </button>
                        </div>
                      ))}
                    </div>
                  </div>
                )}

                <div style={{ marginBottom: 14 }}>
                  <label className="field-label">
                    Tour Stops ({selected.pois.length}) &amp; FAQ ({selected.qa.length})
                  </label>
                  <div className="field-hint">
                    {selected.pois.length > 0
                      ? selected.pois.map((p, i) => `${i + 1}. ${p.name.en}`).join(' · ')
                      : 'No individual sub-stops yet — mobile app will create an overview stop automatically, or use AI Auto-Draft above.'}
                  </div>
                </div>

                <div style={{ marginBottom: 16 }}>
                  <label className="field-label">
                    Admin Feedback Note (Visible to Submitter on Changes / Reject)
                  </label>
                  <textarea
                    className="textarea"
                    style={{ minHeight: 74 }}
                    placeholder="Optional note when approving; required if requesting changes or rejecting..."
                    value={reviewNote}
                    onChange={(e) => setReviewNote(e.target.value)}
                  />
                </div>

                <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
                  <button
                    type="button"
                    className="btn btn-primary"
                    disabled={busy}
                    onClick={() => void handlePublish()}
                  >
                    <CheckCircle2 size={16} />
                    {selected.status === 'approved'
                      ? 'Save Edits & Update Live'
                      : 'Approve & Publish Live'}
                  </button>
                  <button
                    type="button"
                    className="btn btn-outline"
                    disabled={busy}
                    onClick={() => void handleDecision('changes_requested')}
                  >
                    <RotateCcw size={16} /> Request Changes
                  </button>
                  <button
                    type="button"
                    className="btn btn-danger"
                    disabled={busy}
                    onClick={() => void handleDecision('rejected')}
                  >
                    <XCircle size={16} /> Reject
                  </button>
                  {selected.status === 'approved' && (
                    <button
                      type="button"
                      className="btn btn-outline"
                      disabled={busy}
                      onClick={() => void handleUnpublish()}
                    >
                      <EyeOff size={16} /> Unpublish
                    </button>
                  )}
                </div>
              </div>

              <QrPlaqueStudio
                title={selected.name.en}
                city={selected.city}
                stateName={selected.state}
                slug={selected.slug}
                status={selected.status}
              />
            </div>
          )}
        </div>
      )}
    </main>
  );
}
