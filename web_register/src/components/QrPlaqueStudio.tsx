import { logoUrl } from '../brand';
import { useEffect, useState } from 'react';
import QRCode from 'qrcode';
import {
  Check,
  Copy,
  Download,
  Printer,
  ShieldAlert,
  ShieldCheck,
} from 'lucide-react';
import { buildQrPayload } from '../services/registryApi';
import { SubmissionStatus } from '../types';

interface QrPlaqueStudioProps {
  title: string;
  city: string;
  stateName: string;
  slug: string;
  status: SubmissionStatus;
}

type PlaqueFinish = 'limestone' | 'brass';

export function QrPlaqueStudio({
  title,
  city,
  stateName,
  slug,
  status,
}: QrPlaqueStudioProps) {
  const [pngUrl, setPngUrl] = useState('');
  const [svgMarkup, setSvgMarkup] = useState('');
  const [copied, setCopied] = useState(false);
  const [finish, setFinish] = useState<PlaqueFinish>('limestone');

  const resolvedSlug = slug || 'sample-site';
  const qrPayload = buildQrPayload(resolvedSlug);
  const isApproved = status === 'approved';
  const isBrass = finish === 'brass';

  useEffect(() => {
    let active = true;
    const qrDarkColor = isBrass ? '#342C27' : '#703830';
    const qrLightColor = '#FCFBF8';

    async function renderQr() {
      const png = await QRCode.toDataURL(qrPayload, {
        width: 560,
        margin: 4,
        errorCorrectionLevel: 'Q',
        color: {
          dark: qrDarkColor,
          light: qrLightColor,
        },
      });
      const svg = await QRCode.toString(qrPayload, {
        type: 'svg',
        margin: 4,
        errorCorrectionLevel: 'Q',
        color: {
          dark: qrDarkColor,
          light: qrLightColor,
        },
      });
      if (!active) return;
      setPngUrl(png);
      setSvgMarkup(svg);
    }

    void renderQr();
    return () => {
      active = false;
    };
  }, [qrPayload, isBrass]);

  function downloadFile(contentUrl: string, filename: string) {
    const a = document.createElement('a');
    a.href = contentUrl;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    document.body.removeChild(a);
  }

  function handleDownloadSvg() {
    const blob = new Blob([svgMarkup], { type: 'image/svg+xml;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    downloadFile(url, `${resolvedSlug}-naksha-qr.svg`);
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  }

  async function handleCopy() {
    await navigator.clipboard.writeText(qrPayload);
    setCopied(true);
    setTimeout(() => setCopied(false), 1800);
  }

  const locationLine =
    [city, stateName].filter(Boolean).join(', ') || 'Location coordinates';

  return (
    <aside
      className="card card-pad plaque-sheet sticky-col"
      style={{ background: 'var(--surface)' }}
    >
      {/* Header strip */}
      <div
        className="no-print"
        style={{
          display: 'flex',
          alignItems: 'flex-start',
          justifyContent: 'space-between',
          gap: 12,
          flexWrap: 'wrap',
          marginBottom: 14,
        }}
      >
        <div>
          <span
            className="mono"
            style={{
              display: 'block',
              fontSize: '0.68rem',
              fontWeight: 600,
              letterSpacing: '0.1em',
              color: 'var(--primary)',
              textTransform: 'uppercase',
              marginBottom: 4,
            }}
          >
            QR plaque preview
          </span>
          <h3
            className="serif-heading"
            style={{ margin: 0, fontSize: '1.45rem', lineHeight: 1.12 }}
          >
            {title || 'Untitled Heritage Site'}
          </h3>
          <div style={{ fontSize: '0.84rem', color: 'var(--muted)', marginTop: 2 }}>
            {locationLine}
          </div>
        </div>

        <span className={`badge badge-${status}`}>
          {isApproved ? <ShieldCheck size={13} /> : <ShieldAlert size={13} />}
          {isApproved ? 'Verified Live QR' : 'Preview Only'}
        </span>
      </div>

      {/* Finish selector */}
      <div
        className="no-print"
        style={{
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          gap: 10,
          marginBottom: 14,
          flexWrap: 'wrap',
        }}
      >
        <span className="mono" style={{ fontSize: '0.72rem', color: 'var(--muted)' }}>
          PLAQUE FINISH
        </span>
        <div className="pill-bar" role="group" aria-label="Plaque surface finish">
          <button
            type="button"
            className={`pill-tab ${finish === 'limestone' ? 'active' : ''}`}
            onClick={() => setFinish('limestone')}
          >
            Limestone Ivory
          </button>
          <button
            type="button"
            className={`pill-tab ${finish === 'brass' ? 'active' : ''}`}
            onClick={() => setFinish('brass')}
          >
            Dark bronze
          </button>
        </div>
      </div>

      {!isApproved && (
        <div className="alert alert-warn no-print" style={{ marginBottom: 16 }}>
          QR code <code className="mono">{resolvedSlug}</code> is reserved. Downloads and
          live mobile app scanning unlock after your place is approved.
        </div>
      )}

      {/* Museum specimen placard */}
      <div
        className="plaque-print-frame"
        style={{
          position: 'relative',
          borderRadius: 16,
          padding: 18,
          background: isBrass ? '#342C27' : '#FCFBF8',
          border: isBrass ? '1.5px solid #9A6B2F' : '1.5px solid var(--primary)',
          boxShadow: isBrass
            ? '0 14px 32px rgba(16, 42, 37, 0.22)'
            : '0 8px 24px rgba(27, 28, 25, 0.06)',
          marginBottom: 18,
          color: isBrass ? '#FDFCF9' : '#1B1C19',
          transition: 'background-color 220ms ease, border-color 220ms ease',
        }}
      >
        {/* Architectural inner frame with corner rivets */}
        <div
          style={{
            position: 'relative',
            border: isBrass
              ? '1px solid rgba(212, 180, 131, 0.32)'
              : '1px solid var(--border)',
            borderRadius: 11,
            padding: '18px 18px 16px',
            textAlign: 'center',
          }}
        >
          {/* Four Brass / Bronze Corner Pins */}
          {(
            [
              { top: 8, left: 8 },
              { top: 8, right: 8 },
              { bottom: 8, left: 8 },
              { bottom: 8, right: 8 },
            ] as const
          ).map((pos, idx) => (
            <span
              key={idx}
              aria-hidden="true"
              style={{
                position: 'absolute',
                width: 6,
                height: 6,
                borderRadius: '50%',
                background: isBrass ? '#D4B483' : '#9A6B2F',
                opacity: 0.72,
                ...pos,
              }}
            />
          ))}

          {/* Top folio bar */}
          <div
            className="mono"
            style={{
              display: 'flex',
              justifyContent: 'space-between',
              alignItems: 'center',
              gap: 8,
              fontSize: '0.66rem',
              letterSpacing: '0.11em',
              textTransform: 'uppercase',
              color: isBrass ? '#D4B483' : 'var(--primary)',
              borderBottom: isBrass
                ? '1px solid rgba(212, 180, 131, 0.22)'
                : '1px solid var(--border-subtle)',
              paddingBottom: 9,
              marginBottom: 16,
            }}
          >
            <span className="plaque-brand">
              <img src={logoUrl} alt="" width="24" height="24" />
              Naksha AI
            </span>
            <span>REG // {resolvedSlug}</span>
          </div>

          {/* High-contrast Alabaster QR Medallion (always light ground for instant scan accuracy) */}
          <div
            style={{
              display: 'inline-block',
              padding: 10,
              borderRadius: 12,
              background: '#FCFBF8',
              border: isBrass
                ? '1px solid rgba(212, 180, 131, 0.45)'
                : '1px solid var(--border)',
              marginBottom: 14,
              opacity: isApproved ? 1 : 0.76,
            }}
          >
            {pngUrl ? (
              <img
                src={pngUrl}
                alt={`QR code for ${title || resolvedSlug}`}
                style={{
                  width: 196,
                  height: 196,
                  display: 'block',
                  borderRadius: 6,
                }}
              />
            ) : (
              <div
                style={{
                  width: 196,
                  height: 196,
                  background: 'var(--surface-alt)',
                  borderRadius: 6,
                }}
              />
            )}
          </div>

          <div
            className="serif-heading"
            style={{
              fontSize: '1.38rem',
              color: isBrass ? '#FDFCF9' : '#1B1C19',
              lineHeight: 1.12,
            }}
          >
            {title || 'Registered Heritage Place'}
          </div>
          <div
            style={{
              fontSize: '0.8rem',
              color: isBrass ? 'rgba(253, 252, 249, 0.74)' : 'var(--muted)',
              marginTop: 5,
            }}
          >
            Scan with Naksha AI or your phone camera for audio tours &amp; live Q&amp;A
          </div>

          <div
            className="mono"
            style={{
              marginTop: 12,
              padding: '6px 10px',
              borderRadius: 7,
              background: isBrass ? 'rgba(255, 255, 255, 0.08)' : 'var(--surface-alt)',
              border: isBrass
                ? '1px solid rgba(255, 255, 255, 0.14)'
                : '1px solid var(--border-subtle)',
              fontSize: '0.71rem',
              color: isBrass ? '#E7D4B5' : 'var(--primary)',
              wordBreak: 'break-all',
            }}
          >
            {qrPayload}
          </div>
        </div>
      </div>

      {/* Export & print action grid */}
      <div
        className="no-print"
        style={{
          display: 'grid',
          gridTemplateColumns: 'repeat(2, minmax(0, 1fr))',
          gap: 8,
        }}
      >
        <button
          type="button"
          className="btn btn-primary btn-sm"
          disabled={!pngUrl || !isApproved}
          title={
            isApproved
              ? 'Download high-resolution PNG QR'
              : 'Unlocks once approved by Admin'
          }
          onClick={() => downloadFile(pngUrl, `${resolvedSlug}-naksha-qr.png`)}
        >
          <Download size={14} /> Download PNG
        </button>
        <button
          type="button"
          className="btn btn-tonal btn-sm"
          disabled={!svgMarkup || !isApproved}
          title={
            isApproved
              ? 'Download scalable Vector SVG'
              : 'Unlocks once approved by Admin'
          }
          onClick={handleDownloadSvg}
        >
          <Download size={14} /> Vector SVG
        </button>
        <button
          type="button"
          className="btn btn-outline btn-sm"
          disabled={!isApproved}
          title={
            isApproved
              ? 'Print architectural A4 signage sheet'
              : 'Unlocks once approved by Admin'
          }
          onClick={() => window.print()}
        >
          <Printer size={14} /> Print A4 Plaque
        </button>
        <button
          type="button"
          className="btn btn-outline btn-sm"
          onClick={() => void handleCopy()}
        >
          {copied ? <Check size={14} /> : <Copy size={14} />}
          {copied ? 'Copied URL' : 'Copy QR URL'}
        </button>
      </div>
    </aside>
  );
}
