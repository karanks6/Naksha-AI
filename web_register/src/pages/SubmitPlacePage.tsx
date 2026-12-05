import { ChangeEvent, DragEvent, FormEvent, useEffect, useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { User } from 'firebase/auth';
import {
  ArrowLeft,
  Award,
  CheckCircle2,
  ImagePlus,
  MapPin,
  Plus,
  Save,
  Send,
  Star,
  Trash2,
} from 'lucide-react';
import { LocationMapPicker } from '../components/LocationMapPicker';
import { QrPlaqueStudio } from '../components/QrPlaqueStudio';
import { compressImageFileToDataUrl } from '../services/imageUtils';
import {
  checkSlugAvailable,
  fetchSubmissionById,
  saveUserSubmission,
  slugifyTitle,
} from '../services/registryApi';
import {
  PlaceSubmission,
  SiteCategory,
  SitePhoto,
  SubmissionPoi,
  SubmissionQa,
} from '../types';

interface SubmitPlacePageProps {
  user: User;
}

export function SubmitPlacePage({ user }: SubmitPlacePageProps) {
  const { id } = useParams();
  const navigate = useNavigate();

  const [loading, setLoading] = useState(Boolean(id));
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [successMsg, setSuccessMsg] = useState('');

  const [nameEn, setNameEn] = useState('');
  const [nameRegional, setNameRegional] = useState('');
  const [regionalLangCode, setRegionalLangCode] = useState('ta');
  const [slug, setSlug] = useState('');
  const [slugLocked, setSlugLocked] = useState(false);
  const [slugStatus, setSlugStatus] = useState<{ ok: boolean; msg: string } | null>(null);

  const [city, setCity] = useState('');
  const [stateName, setStateName] = useState('');
  const [lat, setLat] = useState(13.0827);
  const [lng, setLng] = useState(80.2707);
  const [radiusM, setRadiusM] = useState(400);
  const [category, setCategory] = useState<SiteCategory>('temple');
  const [unesco, setUnesco] = useState(false);
  const [timings, setTimings] = useState('6:00 AM - 8:00 PM');
  const [feeIndian, setFeeIndian] = useState(0);
  const [feeForeigner, setFeeForeigner] = useState(0);
  const [summaryEn, setSummaryEn] = useState('');
  const [organization, setOrganization] = useState('');

  const [photos, setPhotos] = useState<SitePhoto[]>([]);
  const [photoUrlInput, setPhotoUrlInput] = useState('');
  const [photoCreditInput, setPhotoCreditInput] = useState('');
  const [uploadingPhoto, setUploadingPhoto] = useState(false);
  const [dragOver, setDragOver] = useState(false);

  const [pois, setPois] = useState<SubmissionPoi[]>([]);
  const [qa, setQa] = useState<SubmissionQa[]>([]);
  const [status, setStatus] = useState<PlaceSubmission['status']>('draft');
  const [reviewNote, setReviewNote] = useState('');
  const [version, setVersion] = useState(1);

  useEffect(() => {
    if (!id) return;
    setLoading(true);
    fetchSubmissionById(id)
      .then((item) => {
        if (!item) {
          setError('Submission not found.');
          return;
        }
        setNameEn(item.name?.en ?? '');
        const extraLang = Object.keys(item.name ?? {}).find((k) => k !== 'en');
        if (extraLang) {
          setRegionalLangCode(extraLang);
          setNameRegional(item.name[extraLang] ?? '');
        }
        setSlug(item.slug);
        setSlugLocked(true);
        setCity(item.city);
        setStateName(item.state);
        setLat(item.lat);
        setLng(item.lng);
        setRadiusM(item.radiusM);
        setCategory(item.type);
        setUnesco(item.unesco);
        setTimings(item.timings ?? '');
        setFeeIndian(item.entryFeeInr?.indian ?? 0);
        setFeeForeigner(item.entryFeeInr?.foreigner ?? 0);
        setSummaryEn(item.summary?.en ?? '');
        setOrganization(item.organization ?? '');
        setPhotos(item.photos ?? []);
        setPois(item.pois ?? []);
        setQa(item.qa ?? []);
        setStatus(item.status);
        setReviewNote(item.reviewNote ?? '');
        setVersion(item.version ?? 1);
      })
      .catch((e) => setError(e instanceof Error ? e.message : 'Failed to load draft.'))
      .finally(() => setLoading(false));
  }, [id]);

  function handleNameChange(value: string) {
    setNameEn(value);
    if (!slugLocked && !id) {
      const auto = slugifyTitle([value, city].filter(Boolean).join(' '));
      setSlug(auto);
      setSlugStatus(null);
    }
  }

  async function verifySlug() {
    const clean = slugifyTitle(slug || nameEn);
    setSlug(clean);
    const res = await checkSlugAvailable(clean, id);
    setSlugStatus({
      ok: res.available,
      msg: res.available ? 'QR ID is available!' : res.reason || 'Unavailable',
    });
  }

  async function processImageFiles(fileList: FileList | null) {
    if (!fileList || fileList.length === 0) return;
    if (photos.length >= 5) {
      setError('Maximum 5 photos allowed per place submission.');
      return;
    }
    setUploadingPhoto(true);
    setError('');
    try {
      const nextPhotos = [...photos];
      for (const file of Array.from(fileList)) {
        if (!file.type.startsWith('image/')) continue;
        if (nextPhotos.length >= 5) break;
        const dataUrl = await compressImageFileToDataUrl(file);
        nextPhotos.push({
          url: dataUrl,
          attribution:
            photoCreditInput.trim() ||
            `Photo uploaded by ${user.displayName || user.email || 'Authority'}`,
          order: nextPhotos.length + 1,
        });
      }
      setPhotos(nextPhotos);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Photo compression failed.');
    } finally {
      setUploadingPhoto(false);
    }
  }

  async function handleFileSelect(e: ChangeEvent<HTMLInputElement>) {
    await processImageFiles(e.target.files);
    e.target.value = '';
  }

  async function handleFileDrop(e: DragEvent<HTMLDivElement>) {
    e.preventDefault();
    setDragOver(false);
    if (uploadingPhoto || photos.length >= 5) return;
    await processImageFiles(e.dataTransfer.files);
  }

  function handleAddPhotoUrl() {
    const url = photoUrlInput.trim();
    if (!url.startsWith('https://')) {
      setError('Photo URL must begin with https://');
      return;
    }
    if (photos.length >= 5) {
      setError('Maximum 5 photos allowed per place submission.');
      return;
    }
    setPhotos((prev) => [
      ...prev,
      {
        url,
        attribution:
          photoCreditInput.trim() || 'Contributed external heritage photo',
        order: prev.length + 1,
      },
    ]);
    setPhotoUrlInput('');
  }

  function promoteCoverPhoto(idx: number) {
    setPhotos((prev) => {
      if (idx <= 0 || idx >= prev.length) return prev;
      const picked = prev[idx];
      const rest = prev.filter((_, i) => i !== idx);
      return [picked, ...rest].map((p, i) => ({ ...p, order: i + 1 }));
    });
  }

  function addPoiStop() {
    const order = pois.length + 1;
    setPois((prev) => [
      ...prev,
      {
        id: `${slug || 'stop'}-${order}`,
        order,
        name: { en: '' },
        lat: Number((lat + (order - 1) * 0.00012).toFixed(6)),
        lng: Number((lng + (order - 1) * 0.00012).toFixed(6)),
        triggerRadiusM: 25,
        shortFact: { en: '' },
        segments: [{ id: `s${order}`, order: 1, text: { en: '' } }],
      },
    ]);
  }

  function addQaPair() {
    setQa((prev) => [
      ...prev,
      {
        id: `qa-${prev.length + 1}`,
        question: { en: '' },
        answer: { en: '' },
      },
    ]);
  }

  function scrollToChapter(chapterId: string) {
    document
      .getElementById(chapterId)
      ?.scrollIntoView({ behavior: 'smooth', block: 'start' });
  }

  async function submitForm(targetStatus: 'draft' | 'pending') {
    setError('');
    setSuccessMsg('');
    if (nameEn.trim().length < 2) {
      setError('Please enter a monument or place name (min 2 chars).');
      return;
    }
    if (!city.trim() || !stateName.trim()) {
      setError('Please enter both City/Town and State.');
      return;
    }
    if (summaryEn.trim().length < 10) {
      setError('Please add at least a brief description (min 10 characters).');
      return;
    }

    const cleanSlug = slugifyTitle(slug || `${nameEn}-${city}`);
    if (cleanSlug.length < 3) {
      setError('QR code slug must be at least 3 characters (a-z, 0-9, hyphens).');
      return;
    }

    setSaving(true);
    try {
      const localizedNames: PlaceSubmission['name'] = { en: nameEn.trim() };
      if (nameRegional.trim()) {
        localizedNames[regionalLangCode] = nameRegional.trim();
      }

      const submission: PlaceSubmission = {
        ...(id ? { id } : {}),
        submittedBy: user.uid,
        submitterName: user.displayName || user.email?.split('@')[0] || 'Contributor',
        organization: organization.trim(),
        slug: cleanSlug,
        status: targetStatus,
        name: localizedNames,
        summary: { en: summaryEn.trim() },
        city: city.trim(),
        state: stateName.trim(),
        lat,
        lng,
        radiusM,
        type: category,
        unesco,
        timings: timings.trim(),
        entryFeeInr: { indian: feeIndian, foreigner: feeForeigner },
        thumbnail: photos[0]?.url ?? '',
        imageAttribution: photos[0]?.attribution ?? organization.trim(),
        photos,
        pois: pois
          .filter((p) => p.name.en.trim().length > 0)
          .map((p, idx) => ({
            ...p,
            id: p.id || `${cleanSlug}-stop-${idx + 1}`,
            order: idx + 1,
          })),
        qa: qa.filter(
          (q) => q.question.en.trim().length > 0 && q.answer.en.trim().length > 0
        ),
        version,
      };

      const savedId = await saveUserSubmission(user, submission, targetStatus);
      setStatus(targetStatus);
      setSlug(cleanSlug);
      setSlugLocked(true);
      setSuccessMsg(
        targetStatus === 'pending'
          ? 'Submitted for Admin review! Once approved, your QR code goes live instantly.'
          : 'Draft saved safely.'
      );
      if (!id) {
        navigate(`/submit/${savedId}`, { replace: true });
      }
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Failed to save place submission.');
    } finally {
      setSaving(false);
    }
  }

  if (loading) {
    return (
      <main className="container" style={{ paddingTop: 32 }}>
        <div className="card card-pad" style={{ color: 'var(--muted)' }}>
          Loading submission folio...
        </div>
      </main>
    );
  }

  const liveSlug = slugifyTitle(slug || `${nameEn}-${city}`);

  return (
    <main className="container" style={{ paddingTop: 28, paddingBottom: 80 }}>
      {/* Editorial Header */}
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
          <Link
            to="/dashboard"
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: 6,
              fontSize: '0.84rem',
              fontWeight: 600,
              color: 'var(--muted)',
              marginBottom: 10,
            }}
          >
            <ArrowLeft size={14} /> Back to My Places
          </Link>
          <div style={{ display: 'flex', alignItems: 'center', gap: 10, flexWrap: 'wrap' }}>
            <span className="eyebrow">PLACE SUBMISSION FOLIO</span>
            <span className={`badge badge-${status}`}>{status.replace('_', ' ')}</span>
            <span className="mono" style={{ fontSize: '0.74rem', color: 'var(--muted)' }}>
              v{version}
            </span>
          </div>
          <h1
            className="serif-heading"
            style={{ margin: '10px 0 0', fontSize: 'clamp(1.9rem, 3.6vw, 2.55rem)' }}
          >
            {id ? (
              <>
                Editing: <em>{nameEn || 'Submission'}</em>
              </>
            ) : (
              <>
                Register a Heritage <em>Place &amp; QR</em>
              </>
            )}
          </h1>
        </div>

        {/* Chapter jump pills */}
        <div className="pill-bar" role="navigation" aria-label="Form chapters">
          <button
            type="button"
            className="pill-tab"
            onClick={() => scrollToChapter('chapter-identity')}
          >
            01 // Identity
          </button>
          <button
            type="button"
            className="pill-tab"
            onClick={() => scrollToChapter('chapter-location')}
          >
            02 // Map &amp; GPS
          </button>
          <button
            type="button"
            className="pill-tab"
            onClick={() => scrollToChapter('chapter-photos')}
          >
            03 // Photos ({photos.length}/5)
          </button>
          <button
            type="button"
            className="pill-tab"
            onClick={() => scrollToChapter('chapter-tour')}
          >
            04 // Stops &amp; FAQ ({pois.length + qa.length})
          </button>
        </div>
      </div>

      {reviewNote && (
        <div className="alert alert-warn no-print" style={{ marginBottom: 16 }}>
          <strong className="mono" style={{ fontSize: '0.76rem' }}>
            ADMIN REVIEW NOTE:
          </strong>{' '}
          {reviewNote}
        </div>
      )}
      {error && (
        <div className="alert alert-error no-print" style={{ marginBottom: 16 }}>
          {error}
        </div>
      )}
      {successMsg && (
        <div className="alert alert-ok no-print" style={{ marginBottom: 16 }}>
          {successMsg}
        </div>
      )}

      <div className="split-panel reveal-1">
        <form
          className="no-print"
          style={{ display: 'flex', flexDirection: 'column', gap: 20 }}
          onSubmit={(e: FormEvent) => {
            e.preventDefault();
            void submitForm('pending');
          }}
        >
          {/* CHAPTER 01 */}
          <section id="chapter-identity" className="card card-pad">
            <div
              style={{
                borderBottom: '1px solid var(--border-subtle)',
                paddingBottom: 12,
                marginBottom: 18,
              }}
            >
              <span
                className="mono"
                style={{ fontSize: '0.7rem', color: 'var(--primary)', fontWeight: 600 }}
              >
                CHAPTER 01 // ARCHIVAL IDENTITY &amp; METADATA
              </span>
              <h2 className="serif-heading" style={{ margin: '4px 0 0', fontSize: '1.55rem' }}>
                Monument Title &amp; Permanent Slug
              </h2>
            </div>

            <div className="grid-2" style={{ marginBottom: 14 }}>
              <div>
                <label className="field-label">Place Name (English) *</label>
                <input
                  className="input"
                  required
                  placeholder="e.g. Airavatesvara Temple"
                  value={nameEn}
                  onChange={(e) => handleNameChange(e.target.value)}
                />
              </div>
              <div>
                <label className="field-label">Authority / Trust Name</label>
                <input
                  className="input"
                  placeholder="e.g. Heritage Welfare Committee"
                  value={organization}
                  onChange={(e) => setOrganization(e.target.value)}
                />
              </div>
            </div>

            <div className="grid-2" style={{ marginBottom: 14 }}>
              <div>
                <label className="field-label">Regional Script Name (Optional)</label>
                <div style={{ display: 'flex', gap: 8 }}>
                  <select
                    className="select"
                    style={{ width: 106 }}
                    value={regionalLangCode}
                    onChange={(e) => setRegionalLangCode(e.target.value)}
                  >
                    <option value="hi">Hindi</option>
                    <option value="ta">Tamil</option>
                    <option value="te">Telugu</option>
                    <option value="kn">Kannada</option>
                    <option value="ml">Malayalam</option>
                    <option value="bn">Bengali</option>
                    <option value="mr">Marathi</option>
                    <option value="gu">Gujarati</option>
                    <option value="pa">Punjabi</option>
                  </select>
                  <input
                    className="input"
                    placeholder="Native script title"
                    value={nameRegional}
                    onChange={(e) => setNameRegional(e.target.value)}
                  />
                </div>
              </div>

              <div>
                <label className="field-label">Permanent QR Code Slug *</label>
                <div style={{ display: 'flex', gap: 8 }}>
                  <input
                    className="input mono"
                    style={{ fontSize: '0.86rem' }}
                    disabled={slugLocked && Boolean(id)}
                    value={slug}
                    placeholder="e.g. airavatesvara-darasuram"
                    onChange={(e) => {
                      setSlugLocked(true);
                      setSlug(e.target.value.toLowerCase());
                      setSlugStatus(null);
                    }}
                  />
                  {!id && (
                    <button
                      type="button"
                      className="btn btn-outline btn-sm"
                      onClick={() => void verifySlug()}
                    >
                      Check
                    </button>
                  )}
                </div>
                <div className="field-hint mono" style={{ fontSize: '0.73rem' }}>
                  Route: /s/{liveSlug || 'your-slug'}
                </div>
                {slugStatus && (
                  <div
                    className="field-hint"
                    style={{
                      color: slugStatus.ok ? 'var(--ok)' : 'var(--danger)',
                      display: 'flex',
                      alignItems: 'center',
                      gap: 4,
                      fontWeight: 600,
                    }}
                  >
                    <CheckCircle2 size={13} /> {slugStatus.msg}
                  </div>
                )}
              </div>
            </div>

            <div className="grid-3">
              <div>
                <label className="field-label">Category *</label>
                <select
                  className="select"
                  value={category}
                  onChange={(e) => setCategory(e.target.value as SiteCategory)}
                >
                  <option value="temple">Temple / Sacred Site</option>
                  <option value="fort">Fort / Citadel</option>
                  <option value="monument">Heritage Monument</option>
                  <option value="museum">Museum / Archive</option>
                  <option value="park">Archaeological Park</option>
                </select>
              </div>
              <div>
                <label className="field-label">Opening Timings</label>
                <input
                  className="input"
                  placeholder="6:00 AM - 8:00 PM"
                  value={timings}
                  onChange={(e) => setTimings(e.target.value)}
                />
              </div>
              <div>
                <label className="field-label">Heritage Designation</label>
                <label
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    gap: 8,
                    minHeight: 42,
                    padding: '0 12px',
                    borderRadius: 10,
                    border: unesco
                      ? '1px solid var(--ochre)'
                      : '1px solid var(--border)',
                    background: unesco ? 'var(--ochre-soft)' : 'var(--surface)',
                    fontSize: '0.86rem',
                    fontWeight: 600,
                    color: unesco ? 'var(--ochre)' : 'var(--ink-body)',
                    cursor: 'pointer',
                  }}
                >
                  <input
                    type="checkbox"
                    checked={unesco}
                    onChange={(e) => setUnesco(e.target.checked)}
                  />
                  <Award size={14} /> UNESCO Site
                </label>
              </div>
            </div>

            <div className="grid-2" style={{ marginTop: 14 }}>
              <div>
                <label className="field-label">Indian Entry Fee (INR)</label>
                <input
                  type="number"
                  min={0}
                  className="input"
                  value={feeIndian}
                  onChange={(e) => setFeeIndian(Number(e.target.value))}
                />
              </div>
              <div>
                <label className="field-label">Foreign Visitor Fee (INR)</label>
                <input
                  type="number"
                  min={0}
                  className="input"
                  value={feeForeigner}
                  onChange={(e) => setFeeForeigner(Number(e.target.value))}
                />
              </div>
            </div>

            <div style={{ marginTop: 14 }}>
              <div
                style={{
                  display: 'flex',
                  justifyContent: 'space-between',
                  alignItems: 'baseline',
                }}
              >
                <label className="field-label">History &amp; Visitor Overview *</label>
                <span
                  className="mono"
                  style={{
                    fontSize: '0.7rem',
                    color:
                      summaryEn.trim().length >= 10 ? 'var(--ok)' : 'var(--muted)',
                  }}
                >
                  {summaryEn.trim().length} chars (min 10)
                </span>
              </div>
              <textarea
                className="textarea"
                required
                placeholder="Write a clear overview of the monument's history, architecture, and what visitors should look for..."
                value={summaryEn}
                onChange={(e) => setSummaryEn(e.target.value)}
              />
            </div>
          </section>

          {/* CHAPTER 02 */}
          <section id="chapter-location" className="card card-pad">
            <div
              style={{
                borderBottom: '1px solid var(--border-subtle)',
                paddingBottom: 12,
                marginBottom: 18,
              }}
            >
              <span
                className="mono"
                style={{ fontSize: '0.7rem', color: 'var(--primary)', fontWeight: 600 }}
              >
                CHAPTER 02 // GEOSPATIAL BOUNDARY
              </span>
              <h2 className="serif-heading" style={{ margin: '4px 0 0', fontSize: '1.55rem' }}>
                Exact GPS Coordinates &amp; Arrival Geofence
              </h2>
            </div>

            <div className="grid-2" style={{ marginBottom: 14 }}>
              <div>
                <label className="field-label">City / Town *</label>
                <input
                  className="input"
                  required
                  placeholder="e.g. Thanjavur"
                  value={city}
                  onChange={(e) => setCity(e.target.value)}
                />
              </div>
              <div>
                <label className="field-label">State / UT *</label>
                <input
                  className="input"
                  required
                  placeholder="e.g. Tamil Nadu"
                  value={stateName}
                  onChange={(e) => setStateName(e.target.value)}
                />
              </div>
            </div>

            <div className="grid-3" style={{ marginBottom: 14 }}>
              <div>
                <label className="field-label">Latitude *</label>
                <input
                  type="number"
                  step="any"
                  className="input mono"
                  style={{ fontSize: '0.86rem' }}
                  value={lat}
                  onChange={(e) => setLat(Number(e.target.value))}
                />
              </div>
              <div>
                <label className="field-label">Longitude *</label>
                <input
                  type="number"
                  step="any"
                  className="input mono"
                  style={{ fontSize: '0.86rem' }}
                  value={lng}
                  onChange={(e) => setLng(Number(e.target.value))}
                />
              </div>
              <div>
                <label className="field-label">
                  Geofence Radius (<span className="mono">{radiusM}m</span>)
                </label>
                <input
                  type="number"
                  min={50}
                  max={5000}
                  className="input mono"
                  style={{ fontSize: '0.86rem' }}
                  value={radiusM}
                  onChange={(e) => setRadiusM(Number(e.target.value))}
                />
              </div>
            </div>

            <div
              style={{
                display: 'flex',
                alignItems: 'center',
                gap: 12,
                marginBottom: 14,
              }}
            >
              <MapPin size={14} color="var(--primary)" />
              <input
                type="range"
                min={50}
                max={2000}
                step={25}
                value={Math.min(radiusM, 2000)}
                onChange={(e) => setRadiusM(Number(e.target.value))}
                style={{ flex: 1, accentColor: 'var(--primary)' }}
                aria-label="Arrival geofence radius slider"
              />
              <span className="mono" style={{ fontSize: '0.72rem', color: 'var(--muted)' }}>
                50m – 2km quick slider
              </span>
            </div>

            <LocationMapPicker
              lat={lat}
              lng={lng}
              radiusM={radiusM}
              onChange={(nextLat, nextLng) => {
                setLat(nextLat);
                setLng(nextLng);
              }}
              onDetectedArea={(detectedCity, detectedState) => {
                if (!city.trim() && detectedCity) setCity(detectedCity);
                if (!stateName.trim() && detectedState) setStateName(detectedState);
              }}
            />
          </section>

          {/* CHAPTER 03 */}
          <section id="chapter-photos" className="card card-pad">
            <div
              style={{
                borderBottom: '1px solid var(--border-subtle)',
                paddingBottom: 12,
                marginBottom: 18,
                display: 'flex',
                justifyContent: 'space-between',
                alignItems: 'flex-end',
                gap: 12,
                flexWrap: 'wrap',
              }}
            >
              <div>
                <span
                  className="mono"
                  style={{ fontSize: '0.7rem', color: 'var(--primary)', fontWeight: 600 }}
                >
                  CHAPTER 03 // VISUAL DOCUMENTATION
                </span>
                <h2 className="serif-heading" style={{ margin: '4px 0 0', fontSize: '1.55rem' }}>
                  Archival Site Photography (Up to 5)
                </h2>
              </div>
              <span className="mono" style={{ fontSize: '0.74rem', color: 'var(--muted)' }}>
                {photos.length} / 5 uploaded
              </span>
            </div>

            <div style={{ marginBottom: 14 }}>
              <label className="field-label">Photo Credit / Attribution</label>
              <input
                className="input"
                placeholder="e.g. Temple Trust Archive / Wikimedia Commons"
                value={photoCreditInput}
                onChange={(e) => setPhotoCreditInput(e.target.value)}
              />
            </div>

            <div
              className={`dropzone ${dragOver ? 'active' : ''}`}
              onDragOver={(e) => {
                e.preventDefault();
                setDragOver(true);
              }}
              onDragLeave={() => setDragOver(false)}
              onDrop={(e) => void handleFileDrop(e)}
              style={{ marginBottom: 14 }}
            >
              <ImagePlus
                size={24}
                color="var(--primary)"
                style={{ marginBottom: 6 }}
              />
              <div style={{ fontWeight: 700, fontSize: '0.92rem' }}>
                Drag &amp; drop monument photos here
              </div>
              <div className="field-hint" style={{ marginBottom: 12 }}>
                Automatically compressed client-side for rapid offline caching inside Naksha
                AI.
              </div>
              <label className="btn btn-tonal btn-sm" style={{ cursor: 'pointer' }}>
                <ImagePlus size={14} />
                {uploadingPhoto ? 'Compressing...' : 'Choose Image Files'}
                <input
                  type="file"
                  accept="image/*"
                  multiple
                  hidden
                  disabled={uploadingPhoto || photos.length >= 5}
                  onChange={(e) => void handleFileSelect(e)}
                />
              </label>
            </div>

            <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', marginBottom: 16 }}>
              <input
                className="input"
                style={{ flex: '1 1 240px' }}
                placeholder="Or paste an external https:// image URL..."
                value={photoUrlInput}
                onChange={(e) => setPhotoUrlInput(e.target.value)}
              />
              <button
                type="button"
                className="btn btn-outline"
                onClick={handleAddPhotoUrl}
              >
                Add HTTPS URL
              </button>
            </div>

            {photos.length > 0 && (
              <div style={{ display: 'flex', gap: 12, flexWrap: 'wrap' }}>
                {photos.map((photo, idx) => (
                  <div
                    key={`${idx}-${photo.url.slice(0, 24)}`}
                    className="card"
                    style={{
                      width: 170,
                      overflow: 'hidden',
                      position: 'relative',
                      borderColor: idx === 0 ? 'var(--primary)' : 'var(--border)',
                    }}
                  >
                    <img
                      src={photo.url}
                      alt={`Site ${idx + 1}`}
                      style={{ width: '100%', height: 112, objectFit: 'cover', display: 'block' }}
                    />
                    <div
                      style={{
                        padding: '8px 10px',
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'space-between',
                        gap: 6,
                      }}
                    >
                      <span
                        className="mono"
                        style={{
                          fontSize: '0.7rem',
                          fontWeight: 600,
                          color: idx === 0 ? 'var(--primary)' : 'var(--muted)',
                        }}
                      >
                        {idx === 0 ? '★ COVER PHOTO' : `FRAME 0${idx + 1}`}
                      </span>
                      {idx > 0 && (
                        <button
                          type="button"
                          title="Make cover image"
                          onClick={() => promoteCoverPhoto(idx)}
                          style={{
                            border: '1px solid var(--border)',
                            background: 'var(--surface-alt)',
                            borderRadius: 6,
                            padding: '2px 7px',
                            fontSize: '0.68rem',
                            fontWeight: 700,
                            color: 'var(--ink-body)',
                            cursor: 'pointer',
                            display: 'inline-flex',
                            alignItems: 'center',
                            gap: 3,
                          }}
                        >
                          <Star size={10} /> Cover
                        </button>
                      )}
                    </div>
                    <button
                      type="button"
                      aria-label="Remove photo"
                      style={{
                        position: 'absolute',
                        top: 7,
                        right: 7,
                        width: 26,
                        height: 26,
                        borderRadius: 999,
                        border: 0,
                        background: 'rgba(16, 42, 37, 0.84)',
                        color: '#fff',
                        cursor: 'pointer',
                        display: 'inline-flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                      }}
                      onClick={() =>
                        setPhotos((prev) => prev.filter((_, i) => i !== idx))
                      }
                    >
                      ×
                    </button>
                  </div>
                ))}
              </div>
            )}
          </section>

          {/* CHAPTER 04 */}
          <section id="chapter-tour" className="card card-pad">
            <div
              style={{
                borderBottom: '1px solid var(--border-subtle)',
                paddingBottom: 12,
                marginBottom: 18,
              }}
            >
              <span
                className="mono"
                style={{ fontSize: '0.7rem', color: 'var(--primary)', fontWeight: 600 }}
              >
                CHAPTER 04 // GUIDED WALKING EXPERIENCE
              </span>
              <h2 className="serif-heading" style={{ margin: '4px 0 0', fontSize: '1.55rem' }}>
                Audio Stops &amp; Visitor FAQ (Optional)
              </h2>
              <div className="field-hint">
                Mark specific architectural features inside the complex so Naksha AI
                plays spoken narration automatically as visitors approach them.
              </div>
            </div>

            <div style={{ display: 'flex', flexDirection: 'column', gap: 12, marginBottom: 18 }}>
              {pois.map((poi, idx) => (
                <div
                  key={poi.id}
                  style={{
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
                      marginBottom: 10,
                    }}
                  >
                    <span
                      className="mono"
                      style={{
                        fontSize: '0.75rem',
                        fontWeight: 700,
                        color: 'var(--primary)',
                      }}
                    >
                      AUDIO STOP {String(idx + 1).padStart(2, '0')}
                    </span>
                    <button
                      type="button"
                      className="btn btn-danger btn-sm"
                      onClick={() =>
                        setPois((prev) => prev.filter((_, i) => i !== idx))
                      }
                    >
                      <Trash2 size={13} /> Remove
                    </button>
                  </div>
                  <div className="grid-3" style={{ marginBottom: 10 }}>
                    <input
                      className="input"
                      placeholder="Stop title (e.g. East Gopuram)"
                      value={poi.name.en}
                      onChange={(e) => {
                        const val = e.target.value;
                        setPois((prev) =>
                          prev.map((item, i) =>
                            i === idx ? { ...item, name: { ...item.name, en: val } } : item
                          )
                        );
                      }}
                    />
                    <input
                      type="number"
                      step="any"
                      className="input mono"
                      style={{ fontSize: '0.84rem' }}
                      placeholder="Lat"
                      value={poi.lat}
                      onChange={(e) => {
                        const val = Number(e.target.value);
                        setPois((prev) =>
                          prev.map((item, i) => (i === idx ? { ...item, lat: val } : item))
                        );
                      }}
                    />
                    <input
                      type="number"
                      step="any"
                      className="input mono"
                      style={{ fontSize: '0.84rem' }}
                      placeholder="Lng"
                      value={poi.lng}
                      onChange={(e) => {
                        const val = Number(e.target.value);
                        setPois((prev) =>
                          prev.map((item, i) => (i === idx ? { ...item, lng: val } : item))
                        );
                      }}
                    />
                  </div>
                  <textarea
                    className="textarea"
                    style={{ minHeight: 78 }}
                    placeholder="Audio script read aloud when visitors approach this stop..."
                    value={poi.segments[0]?.text.en ?? ''}
                    onChange={(e) => {
                      const val = e.target.value;
                      setPois((prev) =>
                        prev.map((item, i) =>
                          i === idx
                            ? {
                                ...item,
                                shortFact: { ...item.shortFact, en: val.slice(0, 140) },
                                segments: [{ id: 's1', order: 1, text: { en: val } }],
                              }
                            : item
                        )
                      );
                    }}
                  />
                </div>
              ))}
              <div>
                <button type="button" className="btn btn-tonal btn-sm" onClick={addPoiStop}>
                  <Plus size={14} /> Add Walking Stop
                </button>
              </div>
            </div>

            <div
              style={{
                borderTop: '1px solid var(--border-subtle)',
                paddingTop: 16,
                display: 'flex',
                flexDirection: 'column',
                gap: 12,
              }}
            >
              {qa.map((item, idx) => (
                <div
                  key={item.id}
                  style={{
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
                      gap: 8,
                      marginBottom: 8,
                    }}
                  >
                    <span
                      className="mono"
                      style={{ fontSize: '0.73rem', fontWeight: 700, color: 'var(--muted)' }}
                    >
                      VISITOR FAQ {String(idx + 1).padStart(2, '0')}
                    </span>
                    <button
                      type="button"
                      className="btn btn-danger btn-sm"
                      onClick={() => setQa((prev) => prev.filter((_, i) => i !== idx))}
                    >
                      <Trash2 size={13} />
                    </button>
                  </div>
                  <input
                    className="input"
                    style={{ marginBottom: 8 }}
                    placeholder="Common visitor question (e.g. Is footwear permitted?)"
                    value={item.question.en}
                    onChange={(e) => {
                      const val = e.target.value;
                      setQa((prev) =>
                        prev.map((qItem, i) =>
                          i === idx
                            ? { ...qItem, question: { ...qItem.question, en: val } }
                            : qItem
                        )
                      );
                    }}
                  />
                  <input
                    className="input"
                    placeholder="Official answer..."
                    value={item.answer.en}
                    onChange={(e) => {
                      const val = e.target.value;
                      setQa((prev) =>
                        prev.map((qItem, i) =>
                          i === idx
                            ? { ...qItem, answer: { ...qItem.answer, en: val } }
                            : qItem
                        )
                      );
                    }}
                  />
                </div>
              ))}
              <div>
                <button type="button" className="btn btn-outline btn-sm" onClick={addQaPair}>
                  <Plus size={14} /> Add Visitor FAQ Answer
                </button>
              </div>
            </div>
          </section>

          {/* Submit Footer Card */}
          <div
            className="card card-pad"
            style={{
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              gap: 14,
              flexWrap: 'wrap',
              background: 'var(--surface)',
            }}
          >
            <div style={{ fontSize: '0.84rem', color: 'var(--muted)' }}>
              Submitting queues your dossier for curatorial verification before publishing
              the QR live.
            </div>
            <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
              <button
                type="button"
                className="btn btn-outline"
                disabled={saving}
                onClick={() => void submitForm('draft')}
              >
                <Save size={16} /> Save as Draft
              </button>
              <button type="submit" className="btn btn-primary" disabled={saving}>
                <Send size={16} />{' '}
                {saving ? 'Submitting...' : 'Submit for Admin Approval'}
              </button>
            </div>
          </div>
        </form>

        {/* Sticky Live QR Proof Column */}
        <div>
          <QrPlaqueStudio
            title={nameEn}
            city={city}
            stateName={stateName}
            slug={liveSlug}
            status={status}
          />
        </div>
      </div>
    </main>
  );
}
