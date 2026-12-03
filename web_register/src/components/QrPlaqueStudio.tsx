import { useEffect, useState } from 'react';
import QRCode from 'qrcode';
import { Copy, Download, Printer, ShieldAlert, ShieldCheck } from 'lucide-react';
import { buildQrPayload } from '../services/registryApi';
import { SubmissionStatus } from '../types';

interface QrPlaqueStudioProps {
  title: string;
  city: string;
  stateName: string;
  slug: string;
  status: SubmissionStatus;
}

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

  const qrPayload = buildQrPayload(slug || 'sample-site');
  const isApproved = status === 'approved';

  useEffect(() => {
    let active = true;
    async function renderQr() {
      const png = await QRCode.toDataURL(qrPayload, {
        width: 520,
        margin: 2,
        errorCorrectionLevel: 'Q',
        color: {
          dark: '#164E46',
          light: '#FCFBF8',
        },
      });
      const svg = await QRCode.toString(qrPayload, {
        type: 'svg',
        margin: 2,
        errorCorrectionLevel: 'Q',
        color: {
          dark: '#164E46',
          light: '#FCFBF8',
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
  }, [qrPayload]);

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
    downloadFile(url, `${slug}-naksha-qr.svg`);
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  }

  async function handleCopy() {
    await navigator.clipboard.writeText(qrPayload);
    setCopied(true);
    setTimeout(() => setCopied(false), 1800);
  }

  return (
    <div className="card card-pad plaque-sheet" style={{ background: 'var(--surface)' }}>
      <div
        style={{
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          gap: 12,
          flexWrap: 'wrap',
          marginBottom: 14,
        }}
      >
        <div>
          <span
            className="brand-sub"
            style={{ color: 'var(--primary)', marginBottom: 4 }}
          >
            NAKSHA AI AUTHORITY SIGNBOARD
          </span>
          <h3 style={{ margin: 0, fontSize: '1.25rem' }}>{title || 'Monument Name'}</h3>
          <div style={{ fontSize: '0.88rem', color: 'var(--muted)' }}>
            {[city, stateName].filter(Boolean).join(', ') || 'Location details'}
          </div>
        </div>

        <span className={`badge badge-${status}`}>
          {isApproved ? <ShieldCheck size={14} /> : <ShieldAlert size={14} />}
          {isApproved ? 'Verified & Live for App Scan' : 'Preview — Awaits Admin Approval'}
        </span>
      </div>

      {!isApproved && (
        <div className="alert alert-warn no-print" style={{ marginBottom: 16 }}>
          This QR ID (<code>{slug}</code>) is reserved for your place, but visitors scanning it
          in Naksha AI will only see the live guide once an Admin reviews and approves your
          submission.
        </div>
      )}

      <div
        style={{
          border: '2px solid var(--primary)',
          borderRadius: 16,
          padding: 24,
          background: '#FCFBF8',
          textAlign: 'center',
          maxWidth: 420,
          margin: '0 auto 18px',
        }}
      >
        <div
          style={{
            fontSize: '0.74rem',
            fontWeight: 800,
            letterSpacing: '0.12em',
            color: 'var(--primary)',
            textTransform: 'uppercase',
            marginBottom: 8,
          }}
        >
          NAKSHA AI · LIVING HERITAGE AUDIO GUIDE
        </div>
        {pngUrl && (
          <img
            src={pngUrl}
            alt={`QR code for ${title}`}
            style={{
              width: 220,
              height: 220,
              display: 'block',
              margin: '0 auto 12px',
              borderRadius: 10,
              opacity: isApproved ? 1 : 0.72,
            }}
          />
        )}
        <div style={{ fontWeight: 800, fontSize: '1.08rem', color: '#181A18' }}>
          {title || 'Registered Heritage Place'}
        </div>
        <div style={{ fontSize: '0.84rem', color: '#575B56', marginTop: 4 }}>
          Scan with Naksha AI or your phone camera for audio tours, maps & Q&A
        </div>
        <div
          style={{
            marginTop: 10,
            fontSize: '0.75rem',
            color: 'var(--primary)',
            fontFamily: 'monospace',
            wordBreak: 'break-all',
          }}
        >
          {qrPayload}
        </div>
      </div>

      <div
        className="no-print"
        style={{
          display: 'flex',
          gap: 10,
          flexWrap: 'wrap',
          justifyContent: 'center',
        }}
      >
        <button
          type="button"
          className="btn btn-primary btn-sm"
          disabled={!pngUrl || !isApproved}
          onClick={() => downloadFile(pngUrl, `${slug}-naksha-qr.png`)}
        >
          <Download size={15} /> Download PNG
        </button>
        <button
          type="button"
          className="btn btn-tonal btn-sm"
          disabled={!svgMarkup || !isApproved}
          onClick={handleDownloadSvg}
        >
          <Download size={15} /> Vector SVG
        </button>
        <button
          type="button"
          className="btn btn-outline btn-sm"
          disabled={!isApproved}
          onClick={() => window.print()}
        >
          <Printer size={15} /> Print A4 Plaque
        </button>
        <button
          type="button"
          className="btn btn-outline btn-sm"
          onClick={() => void handleCopy()}
        >
          <Copy size={15} /> {copied ? 'Copied Link' : 'Copy QR URL'}
        </button>
      </div>
    </div>
  );
}
