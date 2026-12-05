import { useEffect, useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import { User } from 'firebase/auth';
import {
  CheckCircle2,
  ExternalLink,
  Eye,
  EyeOff,
  Plus,
  RefreshCw,
  RotateCcw,
  Search,
  ShieldCheck,
  Sparkles,
  Star,
  Trash2,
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

type AdminTab = SubmissionStatus | 'all' | 'audit';

export function AdminDashboardPage({ user }: AdminDashboardPageProps) {
  const [filter, setFilter] = useState<AdminTab>('pending');
  const [items, setItems] = useState<PlaceSubmission[]>([]);
  const [logs, setLogs] = useState<AuditLogEntry[]>([]);
  const [queueSearch, setQueueSearch] = useState('');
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
  const [showGeminiKey, setShowGeminiKey] = useState(false);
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
        text: 'Gemini generated refined English overview, Hindi/Tamil translations, 3 walking stops, and 3 Q&As. Review or tweak fields below before publishing.',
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

  const filteredQueue = useMemo(() => {
    const q = queueSearch.trim().toLowerCase();
    if (!q) return items;
    return items.filter(
      (item) =>
        item.name.en.toLowerCase().includes(q) ||
        item.city.toLowerCase().includes(q) ||
        item.state.toLowerCase().includes(q) ||
        item.slug.toLowerCase().includes(q) ||
        item.submitterName.toLowerCase().includes(q)
    );
  }, [items, queueSearch]);

  const tabs: { key: AdminTab; label: string }[] = [
    { key: 'pending', label: 'Pending Review' },
    { key: 'changes_requested', label: 'Changes Requested' },
    { key: 'approved', label: 'Approved Live' },
    { key: 'rejected', label: 'Rejected' },
    { key: 'all', label: 'All Submissions' },
    { key: 'audit', label: 'Audit Trail' },
  ];

  function formatAuditTime(ts: unknown): string {
    if (ts && typeof ts === 'object' && 'toDate' in ts) {
      const dateFn = (ts as { toDate: () => Date }).toDate;
      if (typeof dateFn === 'function') {
        return dateFn().toLocaleString('en-IN', {
          dateStyle: 'medium',
          timeStyle: 'short',
        });
      }
    }
    return '';
  }

  return (
    <main className="container" style={{ paddingTop: 32, paddingBottom: 80 }}>
      {/* Editorial Curatorial Masthead */}
      <div
        className="no-print reveal"
        style={{
          display: 'flex',
          alignItems: 'flex-end',
          justifyContent: 'space-between',
          gap: 16,
          flexWrap: 'wrap',
          paddingBottom: 20,
          marginBottom: 20,
          borderBottom: '1px solid var(--border)',
        }}
      >
        <div>
          <span
            className="eyebrow"
            style={{
              color: 'var(--accent)',
              background: 'var(--accent-soft)',
              borderColor: 'rgba(166, 58, 20, 0.2)',
              marginBottom: 10,
            }}
          >
            <ShieldCheck size={13} /> CURATORIAL REVIEW DESK · ADMIN ONLY
          </span>
          <h1
            className="serif-heading"
            style={{ margin: 0, fontSize: 'clamp(1.95rem, 3.8vw, 2.65rem)' }}
          >
            Moderate &amp; Publish <em>Heritage Records</em>
          </h1>
        </div>

        <button
          type="button"
          className="btn btn-outline btn-sm"
          disabled={loading}
          onClick={() => void loadQueue(filter)}
        >
          <RefreshCw size={14} /> Refresh Queue
        </button>
      </div>

      {/* Segmented Queue Tabs */}
      <div
        className="no-print reveal-1"
        style={{
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          gap: 12,
          flexWrap: 'wrap',
          marginBottom: 20,
        }}
      >
        <div className="pill-bar" role="tablist" aria-label="Moderation queue filters">
          {tabs.map((tab) => {
            const isActive = filter === tab.key;
            const activeCount =
              tab.key === 'audit' ? logs.length : items.length;
            return (
              <button
                key={tab.key}
                type="button"
                role="tab"
                aria-selected={isActive}
                className={`pill-tab ${isActive ? 'active' : ''}`}
                onClick={() => setFilter(tab.key)}
              >
                {tab.label}
                {isActive && !loading ? ` (${activeCount})` : ''}
              </button>
            );
          })}
        </div>
      </div>

      {message && (
        <div
          className={`alert ${message.kind === 'ok' ? 'alert-ok' : 'alert-error'} no-print`}
          style={{ marginBottom: 18 }}
        >
          {message.text}
        </div>
      )}

      {loading ? (
        <div className="card card-pad" style={{ color: 'var(--muted)' }}>
          Loading curatorial moderation queue...
        </div>
      ) : filter === 'audit' ? (
        <div className="card reveal-2">
          <div
            style={{
              padding: '14px 18px',
              borderBottom: '1px solid var(--border-subtle)',
              display: 'flex',
              justifyContent: 'space-between',
              alignItems: 'center',
            }}
          >
            <span className="mono" style={{ fontSize: '0.73rem', fontWeight: 700 }}>
              IMMUTABLE MODERATION AUDIT LEDGER
            </span>
            <span className="mono" style={{ fontSize: '0.72rem', color: 'var(--muted)' }}>
              {logs.length} recorded actions
            </span>
          </div>
          {logs.length === 0 ? (
            <div style={{ padding: 24, color: 'var(--muted)' }}>
              No admin actions recorded yet.
            </div>
          ) : (
            logs.map((entry) => {
              const timestamp = formatAuditTime(entry.createdAt);
              return (
                <div key={entry.id} className="audit-row">
                  <div>
                    <div style={{ display: 'flex', alignItems: 'center', gap: 10, flexWrap: 'wrap' }}>
                      <span
                        className={`badge badge-${
                          entry.action === 'edited' ? 'approved' : entry.action
                        }`}
                      >
                        {entry.action.replace('_', ' ')}
                      </span>
                      <span className="mono" style={{ fontWeight: 700, fontSize: '0.86rem' }}>
                        /s/{entry.slug}
                      </span>
                      {(entry.action === 'approved' || entry.action === 'edited') && (
                        <Link
                          to={`/s/${entry.slug}`}
                          style={{
                            fontSize: '0.78rem',
                            color: 'var(--primary)',
                            fontWeight: 600,
                            display: 'inline-flex',
                            alignItems: 'center',
                            gap: 4,
                          }}
                        >
                          Open <ExternalLink size={12} />
                        </Link>
                      )}
                    </div>
                    {entry.note && (
                      <div style={{ fontSize: '0.86rem', color: 'var(--ink-body)', marginTop: 6 }}>
                        {entry.note}
                      </div>
                    )}
                  </div>
                  <div
                    className="mono"
                    style={{ fontSize: '0.74rem', color: 'var(--muted)', textAlign: 'right' }}
                  >
                    <div>Curator: {entry.actorName || entry.actorUid}</div>
                    {timestamp && <div style={{ marginTop: 2 }}>{timestamp}</div>}
                  </div>
                </div>
              );
            })
          )}
        </div>
      ) : items.length === 0 ? (
        <div className="card card-pad" style={{ color: 'var(--muted)' }}>
          No submissions in this queue right now.
        </div>
      ) : (
        <div className="admin-desk reveal-2">
          {/* LEFT QUEUE COLUMN */}
          <aside className="no-print" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
            <div style={{ position: 'relative' }}>
              <Search
                size={15}
                color="var(--muted)"
                style={{
                  position: 'absolute',
                  left: 12,
                  top: '50%',
                  transform: 'translateY(-50%)',
                }}
              />
              <input
                className="input"
                style={{ paddingLeft: 36 }}
                placeholder="Filter queue by title, city, slug..."
                value={queueSearch}
                onChange={(e) => setQueueSearch(e.target.value)}
              />
            </div>

            <div className="admin-queue">
              {filteredQueue.map((item) => {
                const isSelected = selected?.id === item.id;
                return (
                  <button
                    key={item.id}
                    type="button"
                    className="card"
                    style={{
                      padding: 14,
                      textAlign: 'left',
                      cursor: 'pointer',
                      borderColor: isSelected ? 'var(--primary)' : 'var(--border)',
                      background: isSelected ? 'var(--primary-soft)' : 'var(--surface)',
                      boxShadow: isSelected
                        ? '0 0 0 1px var(--primary), var(--shadow-xs)'
                        : undefined,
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
                      <div style={{ minWidth: 0, flex: 1 }}>
                        <div
                          style={{
                            display: 'flex',
                            gap: 6,
                            alignItems: 'center',
                            marginBottom: 5,
                          }}
                        >
                          <span className={`badge badge-${item.status}`}>
                            {item.status.replace('_', ' ')}
                          </span>
                          <span
                            className="mono"
                            style={{ fontSize: '0.7rem', color: 'var(--muted)' }}
                          >
                            v{item.version}
                          </span>
                        </div>
                        <div
                          style={{
                            fontWeight: 700,
                            fontSize: '0.98rem',
                            color: 'var(--ink)',
                            whiteSpace: 'nowrap',
                            overflow: 'hidden',
                            textOverflow: 'ellipsis',
                          }}
                        >
                          {item.name.en}
                        </div>
                        <div style={{ fontSize: '0.8rem', color: 'var(--muted)', marginTop: 2 }}>
                          {item.city}, {item.state}
                        </div>
                        <div
                          className="mono"
                          style={{ fontSize: '0.68rem', color: 'var(--muted)', marginTop: 4 }}
                        >
                          {item.submitterName} · {item.photos.length} img · {item.pois.length} stops
                        </div>
                      </div>
                      {item.thumbnail && (
                        <img
                          src={item.thumbnail}
                          alt={item.name.en}
                          style={{
                            width: 56,
                            height: 56,
                            borderRadius: 9,
                            objectFit: 'cover',
                            border: '1px solid var(--border)',
                            flexShrink: 0,
                          }}
                        />
                      )}
                    </div>
                  </button>
                );
              })}
            </div>
          </aside>

          {/* RIGHT MODERATION DESK */}
          {selected && (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 20 }}>
              <div className="card card-pad no-print">
                {/* Inline Editor Masthead */}
                <div
                  style={{
                    display: 'flex',
                    justifyContent: 'space-between',
                    alignItems: 'flex-start',
                    flexWrap: 'wrap',
                    gap: 12,
                    paddingBottom: 16,
                    marginBottom: 18,
                    borderBottom: '1px solid var(--border-subtle)',
                  }}
                >
                  <div>
                    <div
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        gap: 8,
                        marginBottom: 6,
                        flexWrap: 'wrap',
                      }}
                    >
                      <span className={`badge badge-${selected.status}`}>
                        {selected.status.replace('_', ' ')}
                      </span>
                      <span
                        className="mono"
                        style={{ fontSize: '0.73rem', color: 'var(--primary)' }}
                      >
                        /s/{selected.slug}
                      </span>
                      <span
                        className="mono"
                        style={{ fontSize: '0.72rem', color: 'var(--muted)' }}
                      >
                        v{selected.version} · Submitter: {selected.submitterName}
                      </span>
                    </div>
                    <h2
                      className="serif-heading"
                      style={{ margin: 0, fontSize: '1.75rem', lineHeight: 1.12 }}
                    >
                      {selected.name.en || 'Curatorial Inline Editor'}
                    </h2>
                  </div>

                  {selected.status === 'approved' && (
                    <Link
                      to={`/s/${selected.slug}`}
                      className="btn btn-outline btn-sm"
                    >
                      <ExternalLink size={14} /> View Public Exhibit
                    </Link>
                  )}
                </div>

                {/* Optional Gemini AI Co-Curator Drawer */}
                <div
                  style={{
                    padding: 15,
                    borderRadius: 12,
                    background: 'var(--primary-soft)',
                    border: '1px solid rgba(22, 78, 70, 0.2)',
                    marginBottom: 18,
                  }}
                >
                  <div
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      gap: 8,
                      flexWrap: 'wrap',
                      marginBottom: 10,
                    }}
                  >
                    <div
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        gap: 7,
                        fontWeight: 700,
                        fontSize: '0.88rem',
                        color: 'var(--primary)',
                      }}
                    >
                      <Sparkles size={15} /> Gemini AI Co-Curator · Translations, Audio
                      Stops &amp; Q&amp;A
                    </div>
                    <span className="mono" style={{ fontSize: '0.68rem', color: 'var(--primary)' }}>
                      KEY STORED IN BROWSER ONLY
                    </span>
                  </div>
                  <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                    <div style={{ position: 'relative', flex: '1 1 220px' }}>
                      <input
                        type={showGeminiKey ? 'text' : 'password'}
                        className="input"
                        style={{ paddingRight: 40 }}
                        placeholder="Paste Gemini API key..."
                        value={geminiKey}
                        onChange={(e) => setGeminiKey(e.target.value)}
                      />
                      <button
                        type="button"
                        aria-label={showGeminiKey ? 'Hide API key' : 'Show API key'}
                        onClick={() => setShowGeminiKey((v) => !v)}
                        style={{
                          position: 'absolute',
                          right: 8,
                          top: '50%',
                          transform: 'translateY(-50%)',
                          border: 0,
                          background: 'transparent',
                          color: 'var(--muted)',
                          cursor: 'pointer',
                          padding: 4,
                          display: 'inline-flex',
                        }}
                      >
                        {showGeminiKey ? <EyeOff size={15} /> : <Eye size={15} />}
                      </button>
                    </div>
                    <button
                      type="button"
                      className="btn btn-primary btn-sm"
                      disabled={generatingAi}
                      onClick={() => void handleGeminiAiDraft()}
                    >
                      <Sparkles size={14} />
                      {generatingAi
                        ? 'Drafting with Gemini...'
                        : 'Auto-Draft Stops, Q&A & Hi/Ta'}
                    </button>
                  </div>
                </div>

                {/* Core Metadata */}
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

                <div className="grid-3" style={{ marginBottom: 14 }}>
                  <div>
                    <label className="field-label">Latitude</label>
                    <input
                      type="number"
                      step="any"
                      className="input mono"
                      style={{ fontSize: '0.84rem' }}
                      value={selected.lat}
                      onChange={(e) =>
                        setSelected({ ...selected, lat: Number(e.target.value) })
                      }
                    />
                  </div>
                  <div>
                    <label className="field-label">Longitude</label>
                    <input
                      type="number"
                      step="any"
                      className="input mono"
                      style={{ fontSize: '0.84rem' }}
                      value={selected.lng}
                      onChange={(e) =>
                        setSelected({ ...selected, lng: Number(e.target.value) })
                      }
                    />
                  </div>
                  <div>
                    <label className="field-label">Geofence Radius (m)</label>
                    <input
                      type="number"
                      min={50}
                      max={5000}
                      className="input mono"
                      style={{ fontSize: '0.84rem' }}
                      value={selected.radiusM}
                      onChange={(e) =>
                        setSelected({ ...selected, radiusM: Number(e.target.value) })
                      }
                    />
                  </div>
                </div>

                <div style={{ marginBottom: 16 }}>
                  <LocationMapPicker
                    lat={selected.lat}
                    lng={selected.lng}
                    radiusM={selected.radiusM}
                    onChange={(nextLat, nextLng) =>
                      setSelected({ ...selected, lat: nextLat, lng: nextLng })
                    }
                  />
                </div>

                <div style={{ marginBottom: 14 }}>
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

                {(selected.summary.hi || selected.summary.ta) && (
                  <div className="grid-2" style={{ marginBottom: 14 }}>
                    <div>
                      <label className="field-label">Hindi Summary (AI / Translated)</label>
                      <textarea
                        className="textarea"
                        style={{ minHeight: 86 }}
                        value={selected.summary.hi ?? ''}
                        onChange={(e) =>
                          setSelected({
                            ...selected,
                            summary: { ...selected.summary, hi: e.target.value },
                          })
                        }
                      />
                    </div>
                    <div>
                      <label className="field-label">Tamil Summary (AI / Translated)</label>
                      <textarea
                        className="textarea"
                        style={{ minHeight: 86 }}
                        value={selected.summary.ta ?? ''}
                        onChange={(e) =>
                          setSelected({
                            ...selected,
                            summary: { ...selected.summary, ta: e.target.value },
                          })
                        }
                      />
                    </div>
                  </div>
                )}

                {/* Curated Photos Strip */}
                {selected.photos.length > 0 && (
                  <div style={{ marginBottom: 16 }}>
                    <label className="field-label">
                      Submitted Photographs ({selected.photos.length})
                    </label>
                    <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
                      {selected.photos.map((photo, idx) => (
                        <div
                          key={`${idx}-${photo.url.slice(0, 16)}`}
                          className="card"
                          style={{
                            position: 'relative',
                            width: 146,
                            overflow: 'hidden',
                            borderColor: idx === 0 ? 'var(--primary)' : 'var(--border)',
                          }}
                        >
                          <img
                            src={photo.url}
                            alt={`Submitted ${idx + 1}`}
                            style={{
                              width: '100%',
                              height: 92,
                              objectFit: 'cover',
                              display: 'block',
                            }}
                          />
                          <div
                            style={{
                              padding: '6px 8px',
                              display: 'flex',
                              justifyContent: 'space-between',
                              alignItems: 'center',
                              gap: 4,
                            }}
                          >
                            <span
                              className="mono"
                              style={{
                                fontSize: '0.67rem',
                                fontWeight: 700,
                                color: idx === 0 ? 'var(--primary)' : 'var(--muted)',
                              }}
                            >
                              {idx === 0 ? '★ COVER' : `#${idx + 1}`}
                            </span>
                            {idx > 0 && (
                              <button
                                type="button"
                                onClick={() => {
                                  const picked = selected.photos[idx];
                                  const nextPhotos = [
                                    picked,
                                    ...selected.photos.filter((_, i) => i !== idx),
                                  ].map((p, orderIdx) => ({ ...p, order: orderIdx + 1 }));
                                  setSelected({
                                    ...selected,
                                    photos: nextPhotos,
                                    thumbnail: nextPhotos[0]?.url ?? '',
                                    imageAttribution:
                                      nextPhotos[0]?.attribution ?? selected.imageAttribution,
                                  });
                                }}
                                style={{
                                  border: '1px solid var(--border)',
                                  background: 'var(--surface-alt)',
                                  borderRadius: 5,
                                  padding: '2px 6px',
                                  fontSize: '0.66rem',
                                  fontWeight: 700,
                                  cursor: 'pointer',
                                  display: 'inline-flex',
                                  alignItems: 'center',
                                  gap: 3,
                                }}
                              >
                                <Star size={9} /> Cover
                              </button>
                            )}
                          </div>
                          <button
                            type="button"
                            title="Remove photo"
                            style={{
                              position: 'absolute',
                              top: 5,
                              right: 5,
                              width: 22,
                              height: 22,
                              borderRadius: 999,
                              border: 0,
                              background: 'rgba(16, 42, 37, 0.84)',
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

                {/* Tour Stops & FAQ Inspector */}
                <div
                  style={{
                    marginBottom: 16,
                    padding: 14,
                    borderRadius: 12,
                    background: 'var(--surface-alt)',
                    border: '1px solid var(--border-subtle)',
                  }}
                >
                  <div
                    style={{
                      display: 'flex',
                      justifyContent: 'space-between',
                      alignItems: 'center',
                      flexWrap: 'wrap',
                      gap: 8,
                      marginBottom: 10,
                    }}
                  >
                    <span className="field-label" style={{ margin: 0 }}>
                      Walking Stops ({selected.pois.length}) &amp; FAQ ({selected.qa.length})
                    </span>
                    <div style={{ display: 'flex', gap: 6 }}>
                      <button
                        type="button"
                        className="btn btn-outline btn-sm"
                        onClick={() =>
                          setSelected({
                            ...selected,
                            pois: [
                              ...selected.pois,
                              {
                                id: `${selected.slug}-stop-${selected.pois.length + 1}`,
                                order: selected.pois.length + 1,
                                name: { en: '' },
                                lat: selected.lat,
                                lng: selected.lng,
                                triggerRadiusM: 25,
                                shortFact: { en: '' },
                                segments: [{ id: 's1', order: 1, text: { en: '' } }],
                              },
                            ],
                          })
                        }
                      >
                        <Plus size={12} /> Stop
                      </button>
                      <button
                        type="button"
                        className="btn btn-outline btn-sm"
                        onClick={() =>
                          setSelected({
                            ...selected,
                            qa: [
                              ...selected.qa,
                              {
                                id: `qa-${selected.qa.length + 1}`,
                                question: { en: '' },
                                answer: { en: '' },
                              },
                            ],
                          })
                        }
                      >
                        <Plus size={12} /> FAQ
                      </button>
                    </div>
                  </div>

                  {selected.pois.length === 0 && selected.qa.length === 0 ? (
                    <div className="field-hint" style={{ marginTop: 0 }}>
                      No custom sub-stops or Q&amp;As yet. Use Gemini Co-Curator above or
                      click + Stop / + FAQ to add curatorial entries.
                    </div>
                  ) : (
                    <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
                      {selected.pois.map((poi, idx) => (
                        <div
                          key={`${poi.id}-${idx}`}
                          style={{
                            padding: 10,
                            borderRadius: 9,
                            background: 'var(--surface)',
                            border: '1px solid var(--border-subtle)',
                          }}
                        >
                          <div
                            style={{
                              display: 'flex',
                              gap: 8,
                              alignItems: 'center',
                              marginBottom: 8,
                            }}
                          >
                            <span
                              className="mono"
                              style={{ fontSize: '0.7rem', color: 'var(--primary)' }}
                            >
                              STOP {idx + 1}
                            </span>
                            <input
                              className="input"
                              style={{ padding: '7px 10px', fontSize: '0.86rem' }}
                              placeholder="Stop title"
                              value={poi.name.en}
                              onChange={(e) => {
                                const val = e.target.value;
                                setSelected({
                                  ...selected,
                                  pois: selected.pois.map((item, i) =>
                                    i === idx
                                      ? { ...item, name: { ...item.name, en: val } }
                                      : item
                                  ),
                                });
                              }}
                            />
                            <button
                              type="button"
                              aria-label="Delete stop"
                              className="btn btn-danger btn-sm"
                              onClick={() =>
                                setSelected({
                                  ...selected,
                                  pois: selected.pois.filter((_, i) => i !== idx),
                                })
                              }
                            >
                              <Trash2 size={12} />
                            </button>
                          </div>
                          <textarea
                            className="textarea"
                            style={{ minHeight: 62, fontSize: '0.86rem' }}
                            placeholder="Narration script..."
                            value={poi.segments[0]?.text.en ?? ''}
                            onChange={(e) => {
                              const val = e.target.value;
                              setSelected({
                                ...selected,
                                pois: selected.pois.map((item, i) =>
                                  i === idx
                                    ? {
                                        ...item,
                                        shortFact: {
                                          ...item.shortFact,
                                          en: val.slice(0, 140),
                                        },
                                        segments: [{ id: 's1', order: 1, text: { en: val } }],
                                      }
                                    : item
                                ),
                              });
                            }}
                          />
                        </div>
                      ))}

                      {selected.qa.map((item, idx) => (
                        <div
                          key={`${item.id}-${idx}`}
                          style={{
                            padding: 10,
                            borderRadius: 9,
                            background: 'var(--surface)',
                            border: '1px solid var(--border-subtle)',
                          }}
                        >
                          <div
                            style={{
                              display: 'flex',
                              gap: 8,
                              alignItems: 'center',
                              marginBottom: 6,
                            }}
                          >
                            <span
                              className="mono"
                              style={{ fontSize: '0.7rem', color: 'var(--muted)' }}
                            >
                              Q&amp;A {idx + 1}
                            </span>
                            <input
                              className="input"
                              style={{ padding: '7px 10px', fontSize: '0.86rem' }}
                              placeholder="Question"
                              value={item.question.en}
                              onChange={(e) => {
                                const val = e.target.value;
                                setSelected({
                                  ...selected,
                                  qa: selected.qa.map((qItem, i) =>
                                    i === idx
                                      ? {
                                          ...qItem,
                                          question: { ...qItem.question, en: val },
                                        }
                                      : qItem
                                  ),
                                });
                              }}
                            />
                            <button
                              type="button"
                              aria-label="Delete FAQ"
                              className="btn btn-danger btn-sm"
                              onClick={() =>
                                setSelected({
                                  ...selected,
                                  qa: selected.qa.filter((_, i) => i !== idx),
                                })
                              }
                            >
                              <Trash2 size={12} />
                            </button>
                          </div>
                          <input
                            className="input"
                            style={{ padding: '7px 10px', fontSize: '0.86rem' }}
                            placeholder="Answer"
                            value={item.answer.en}
                            onChange={(e) => {
                              const val = e.target.value;
                              setSelected({
                                ...selected,
                                qa: selected.qa.map((qItem, i) =>
                                  i === idx
                                    ? {
                                        ...qItem,
                                        answer: { ...qItem.answer, en: val },
                                      }
                                    : qItem
                                ),
                              });
                            }}
                          />
                        </div>
                      ))}
                    </div>
                  )}
                </div>

                {/* Review Note & Actions */}
                <div style={{ marginBottom: 16 }}>
                  <label className="field-label">
                    Curator Feedback Note (Visible to Submitter on Changes / Reject)
                  </label>
                  <textarea
                    className="textarea"
                    style={{ minHeight: 74 }}
                    placeholder="Optional note when approving; required if requesting changes or rejecting..."
                    value={reviewNote}
                    onChange={(e) => setReviewNote(e.target.value)}
                  />
                </div>

                <div
                  style={{
                    display: 'flex',
                    gap: 10,
                    flexWrap: 'wrap',
                    paddingTop: 14,
                    borderTop: '1px solid var(--border-subtle)',
                  }}
                >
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
