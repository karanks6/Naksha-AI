import { FormEvent, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import {
  createUserWithEmailAndPassword,
  sendEmailVerification,
  signInWithEmailAndPassword,
  signInWithPopup,
  updateProfile,
} from 'firebase/auth';
import { auth, googleProvider } from '../firebase';
import { ensureUserProfile } from '../services/registryApi';

export function AuthPage() {
  const navigate = useNavigate();
  const [mode, setMode] = useState<'login' | 'register'>('login');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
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
    <main className="container" style={{ paddingTop: 42, paddingBottom: 64 }}>
      <div className="card card-pad" style={{ maxWidth: 480, margin: '0 auto' }}>
        <span className="brand-sub" style={{ color: 'var(--primary)', marginBottom: 6 }}>
          NAKSHA AI REGISTER ACCOUNT
        </span>
        <h1 style={{ margin: '0 0 8px', fontSize: '1.65rem' }}>
          {mode === 'login' ? 'Sign in to manage places' : 'Create contributor account'}
        </h1>
        <p style={{ margin: '0 0 20px', color: 'var(--muted)', fontSize: '0.9rem' }}>
          Register monuments, upload photos, track Admin approval, and print your live QR
          plaque.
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
          Continue with Google
        </button>

        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            gap: 10,
            color: 'var(--muted)',
            fontSize: '0.8rem',
            marginBottom: 16,
          }}
        >
          <hr style={{ flex: 1, border: 0, borderTop: '1px solid var(--border-subtle)' }} />
          OR USE EMAIL
          <hr style={{ flex: 1, border: 0, borderTop: '1px solid var(--border-subtle)' }} />
        </div>

        <form onSubmit={(e) => void handleSubmit(e)}>
          {mode === 'register' && (
            <>
              <div style={{ marginBottom: 14 }}>
                <label className="field-label">Your Name</label>
                <input
                  className="input"
                  required
                  placeholder="e.g. Karthik Sundaram"
                  value={displayName}
                  onChange={(e) => setDisplayName(e.target.value)}
                />
              </div>
              <div style={{ marginBottom: 14 }}>
                <label className="field-label">Temple / Trust / Local Body (Optional)</label>
                <input
                  className="input"
                  placeholder="e.g. Sri Ranganathaswamy Devasthanam"
                  value={organization}
                  onChange={(e) => setOrganization(e.target.value)}
                />
              </div>
            </>
          )}

          <div style={{ marginBottom: 14 }}>
            <label className="field-label">Email Address</label>
            <input
              type="email"
              className="input"
              required
              value={email}
              onChange={(e) => setEmail(e.target.value)}
            />
          </div>

          <div style={{ marginBottom: 18 }}>
            <label className="field-label">Password</label>
            <input
              type="password"
              className="input"
              required
              minLength={6}
              value={password}
              onChange={(e) => setPassword(e.target.value)}
            />
          </div>

          <button
            type="submit"
            className="btn btn-primary"
            style={{ width: '100%' }}
            disabled={loading}
          >
            {loading
              ? 'Please wait...'
              : mode === 'login'
              ? 'Sign In'
              : 'Create Account'}
          </button>
        </form>

        <div style={{ marginTop: 18, textAlign: 'center', fontSize: '0.88rem' }}>
          {mode === 'login' ? (
            <>
              New site authority or contributor?{' '}
              <button
                type="button"
                style={{
                  background: 'none',
                  border: 0,
                  color: 'var(--primary)',
                  fontWeight: 700,
                  cursor: 'pointer',
                }}
                onClick={() => setMode('register')}
              >
                Register here
              </button>
            </>
          ) : (
            <>
              Already registered?{' '}
              <button
                type="button"
                style={{
                  background: 'none',
                  border: 0,
                  color: 'var(--primary)',
                  fontWeight: 700,
                  cursor: 'pointer',
                }}
                onClick={() => setMode('login')}
              >
                Sign in
              </button>
            </>
          )}
        </div>
      </div>
    </main>
  );
}
