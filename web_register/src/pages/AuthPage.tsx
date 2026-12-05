import { FormEvent, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import {
  createUserWithEmailAndPassword,
  sendEmailVerification,
  signInWithEmailAndPassword,
  signInWithPopup,
  updateProfile,
} from 'firebase/auth';
import { Eye, EyeOff, ShieldCheck } from 'lucide-react';
import { auth, googleProvider } from '../firebase';
import { ensureUserProfile } from '../services/registryApi';

function GoogleMark() {
  return (
    <svg width="18" height="18" viewBox="0 0 24 24" aria-hidden="true">
      <path
        fill="#4285F4"
        d="M23.745 12.27c0-.79-.07-1.54-.19-2.27H12v4.51h6.6c-.29 1.52-1.14 2.82-2.4 3.68v3.05h3.88c2.27-2.09 3.665-5.17 3.665-8.97Z"
      />
      <path
        fill="#34A853"
        d="M12 24c3.24 0 5.95-1.08 7.93-2.91l-3.88-3.05c-1.08.72-2.45 1.16-4.05 1.16-3.12 0-5.77-2.11-6.72-4.96H1.29v3.14C3.26 21.3 7.31 24 12 24Z"
      />
      <path
        fill="#FBBC05"
        d="M5.28 14.24c-.24-.72-.38-1.49-.38-2.24s.14-1.52.38-2.24V6.62H1.29C.47 8.24 0 10.06 0 12s.47 3.76 1.29 5.38l3.99-3.14Z"
      />
      <path
        fill="#EA4335"
        d="M12 4.75c1.77 0 3.35.61 4.6 1.8l3.42-3.42C17.95 1.19 15.24 0 12 0 7.31 0 3.26 2.7 1.29 6.62l3.99 3.14c.95-2.85 3.6-4.96 6.72-4.96Z"
      />
    </svg>
  );
}

export function AuthPage() {
  const navigate = useNavigate();
  const [mode, setMode] = useState<'login' | 'register'>('login');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [displayName, setDisplayName] = useState('');
  const [organization, setOrganization] = useState('');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');

  async function handleGoogle() {
    setLoading(true);
    setError('');
    try {
      const cred = await signInWithPopup(auth, googleProvider);
      await ensureUserProfile(cred.user);
      navigate('/dashboard');
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Google sign-in failed.');
    } finally {
      setLoading(false);
    }
  }

  async function handleSubmit(e: FormEvent) {
    e.preventDefault();
    setLoading(true);
    setError('');
    try {
      if (mode === 'register') {
        const cred = await createUserWithEmailAndPassword(auth, email.trim(), password);
        if (displayName.trim()) {
          await updateProfile(cred.user, { displayName: displayName.trim() });
        }
        await ensureUserProfile(cred.user, {
          displayName: displayName.trim(),
          organization: organization.trim(),
        });
        try {
          await sendEmailVerification(cred.user);
        } catch {
          // Optional best effort.
        }
      } else {
        const cred = await signInWithEmailAndPassword(auth, email.trim(), password);
        await ensureUserProfile(cred.user);
      }
      navigate('/dashboard');
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Authentication failed.');
    } finally {
      setLoading(false);
    }
  }

  return (
    <main className="container" style={{ paddingTop: 38, paddingBottom: 64 }}>
      <div className="split-panel reveal" style={{ maxWidth: 980, margin: '0 auto', alignItems: 'stretch' }}>
        {/* Left Dossier Context Panel */}
        <div
          className="card card-pad"
          style={{
            background: 'var(--primary-deep)',
            color: '#FDFCF9',
            display: 'flex',
            flexDirection: 'column',
            justifyContent: 'space-between',
            border: '1px solid #0B1F1B',
          }}
        >
          <div>
            <span
              className="mono"
              style={{
                fontSize: '0.72rem',
                letterSpacing: '0.12em',
                color: '#A7CBC3',
                display: 'inline-flex',
                alignItems: 'center',
                gap: 6,
              }}
            >
              <ShieldCheck size={14} /> CURATORIAL &amp; CONTRIBUTOR ACCESS
            </span>
            <h1 className="serif-heading" style={{ margin: '14px 0 14px', fontSize: '2.4rem', color: '#FDFCF9' }}>
              Bring your local <em style={{ color: '#D9A789' }}>heritage</em> onto the live map.
            </h1>
            <p style={{ margin: 0, color: '#CAD8D4', fontSize: '0.94rem', lineHeight: 1.65 }}>
              Sign in as a heritage authority, temple caretaker, museum guide, or local
              contributor to register monuments and manage QR plaques.
            </p>
          </div>

          <div
            style={{
              marginTop: 28,
              paddingTop: 18,
              borderTop: '1px solid rgba(255, 255, 255, 0.12)',
              display: 'flex',
              flexDirection: 'column',
              gap: 10,
              fontSize: '0.84rem',
              color: '#C5D3CF',
            }}
          >
            <div>• Any registered user can submit places for review.</div>
            <div>• Admins verify facts, refine coordinates, and publish live.</div>
            <div>• Printed QR boards update dynamically without reprinting.</div>
          </div>
        </div>

        {/* Right Form Card */}
        <div className="card card-pad">
          <div className="pill-bar" style={{ marginBottom: 20 }}>
            <button
              type="button"
              className={`pill-tab ${mode === 'login' ? 'active' : ''}`}
              onClick={() => {
                setMode('login');
                setError('');
              }}
            >
              Sign In
            </button>
            <button
              type="button"
              className={`pill-tab ${mode === 'register' ? 'active' : ''}`}
              onClick={() => {
                setMode('register');
                setError('');
              }}
            >
              Create Account
            </button>
          </div>

          <h2 style={{ margin: '0 0 6px', fontSize: '1.45rem' }}>
            {mode === 'login' ? 'Welcome back' : 'Register as a contributor'}
          </h2>
          <p style={{ margin: '0 0 18px', color: 'var(--muted)', fontSize: '0.88rem' }}>
            {mode === 'login'
              ? 'Sign in with Google or your registered email to access your places or the Admin Desk.'
              : 'Create your free account to submit places and generate QR plaques.'}
          </p>

          {error && (
            <div className="alert alert-error" style={{ marginBottom: 16 }}>
              {error}
            </div>
          )}

          <button
            type="button"
            className="btn btn-outline"
            style={{ width: '100%', marginBottom: 16 }}
            disabled={loading}
            onClick={() => void handleGoogle()}
          >
            <GoogleMark /> Continue with Google
          </button>

          <div
            className="mono"
            style={{
              display: 'flex',
              alignItems: 'center',
              gap: 10,
              color: 'var(--muted)',
              fontSize: '0.72rem',
              letterSpacing: '0.08em',
              marginBottom: 16,
            }}
          >
            <hr style={{ flex: 1, border: 0, borderTop: '1px solid var(--border-subtle)' }} />
            OR EMAIL
            <hr style={{ flex: 1, border: 0, borderTop: '1px solid var(--border-subtle)' }} />
          </div>

          <form onSubmit={(e) => void handleSubmit(e)}>
            {mode === 'register' && (
              <div className="grid-2" style={{ marginBottom: 14 }}>
                <div>
                  <label className="field-label">Full Name *</label>
                  <input
                    className="input"
                    required
                    placeholder="e.g. Karthik Sundaram"
                    value={displayName}
                    onChange={(e) => setDisplayName(e.target.value)}
                  />
                </div>
                <div>
                  <label className="field-label">Organization (Optional)</label>
                  <input
                    className="input"
                    placeholder="Trust / Local Body"
                    value={organization}
                    onChange={(e) => setOrganization(e.target.value)}
                  />
                </div>
              </div>
            )}

            <div style={{ marginBottom: 14 }}>
              <label className="field-label">Email Address</label>
              <input
                type="email"
                className="input"
                required
                placeholder="name@example.com"
                value={email}
                onChange={(e) => setEmail(e.target.value)}
              />
            </div>

            <div style={{ marginBottom: 18 }}>
              <label className="field-label">Password</label>
              <div style={{ position: 'relative' }}>
                <input
                  type={showPassword ? 'text' : 'password'}
                  className="input"
                  style={{ paddingRight: 42 }}
                  required
                  minLength={6}
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                />
                <button
                  type="button"
                  aria-label={showPassword ? 'Hide password' : 'Show password'}
                  style={{
                    position: 'absolute',
                    right: 10,
                    top: '50%',
                    transform: 'translateY(-50%)',
                    background: 'none',
                    border: 0,
                    color: 'var(--muted)',
                    cursor: 'pointer',
                    padding: 4,
                  }}
                  onClick={() => setShowPassword((prev) => !prev)}
                >
                  {showPassword ? <EyeOff size={16} /> : <Eye size={16} />}
                </button>
              </div>
            </div>

            <button
              type="submit"
              className="btn btn-primary"
              style={{ width: '100%' }}
              disabled={loading}
            >
              {loading
                ? 'Authenticating...'
                : mode === 'login'
                ? 'Sign In to Portal'
                : 'Create Account & Continue'}
            </button>
          </form>
        </div>
      </div>
    </main>
  );
}
