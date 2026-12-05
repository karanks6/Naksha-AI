import { useState } from 'react';
import { Link, useLocation } from 'react-router-dom';
import { User } from 'firebase/auth';
import { LogOut, Menu, PlusCircle, Shield, UserCheck, X } from 'lucide-react';

interface NavbarProps {
  user: User | null;
  isAdmin: boolean;
  onSignOut: () => Promise<void>;
}

function NakshaCrestSvg() {
  return (
    <svg
      width="22"
      height="22"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.8"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      <circle cx="12" cy="12" r="9.5" opacity="0.5" />
      <polygon points="12,3.5 14.4,10.5 12,12 9.6,10.5" fill="currentColor" />
      <polygon points="12,20.5 14.4,13.5 12,12 9.6,13.5" opacity="0.45" />
      <circle cx="12" cy="12" r="1.4" fill="#FDFCF9" stroke="none" />
    </svg>
  );
}

export function Navbar({ user, isAdmin, onSignOut }: NavbarProps) {
  const location = useLocation();
  const [mobileOpen, setMobileOpen] = useState(false);

  const initials = (user?.displayName || user?.email || 'U')
    .trim()
    .slice(0, 1)
    .toUpperCase();

  return (
    <header className="navbar no-print">
      <div className="container navbar-inner">
        <Link to="/" className="brand" onClick={() => setMobileOpen(false)}>
          <span className="brand-crest">
            <NakshaCrestSvg />
          </span>
          <span>
            Naksha AI Register
            <span className="brand-sub">Heritage Signboard &amp; QR Archive</span>
          </span>
        </Link>

        <nav className="nav-links desktop-nav" aria-label="Primary navigation">
          <Link
            to="/"
            className={`nav-link-text ${location.pathname === '/' ? 'active' : ''}`}
          >
            Directory
          </Link>

          {user ? (
            <>
              <Link
                to="/dashboard"
                className={`nav-link-text ${
                  location.pathname === '/dashboard' ? 'active' : ''
                }`}
              >
                My Places
              </Link>
              <Link
                to="/submit"
                className={`btn btn-sm ${
                  location.pathname.startsWith('/submit')
                    ? 'btn-tonal'
                    : 'btn-primary'
                }`}
              >
                <PlusCircle size={15} /> Register Place
              </Link>
              {isAdmin && (
                <Link
                  to="/admin"
                  className={`btn btn-sm ${
                    location.pathname.startsWith('/admin')
                      ? 'btn-accent'
                      : 'btn-outline'
                  }`}
                >
                  <Shield size={14} /> Admin Desk
                </Link>
              )}
              <div
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: 6,
                  padding: '3px 10px 3px 4px',
                  borderRadius: 999,
                  background: 'var(--surface-alt)',
                  border: '1px solid var(--border)',
                  fontSize: '0.8rem',
                  fontWeight: 600,
                }}
                title={user.email ?? 'Signed in contributor'}
              >
                <span
                  style={{
                    width: 24,
                    height: 24,
                    borderRadius: 999,
                    background: isAdmin ? 'var(--accent)' : 'var(--primary)',
                    color: '#ffffff',
                    display: 'inline-flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    fontSize: '0.72rem',
                    fontWeight: 800,
                  }}
                >
                  {initials}
                </span>
                <span style={{ maxWidth: 110, overflow: 'hidden', textOverflow: 'ellipsis' }}>
                  {isAdmin ? 'Admin' : user.displayName?.split(' ')[0] || 'Contributor'}
                </span>
              </div>
              <button
                type="button"
                className="btn btn-outline btn-sm"
                title="Sign out"
                onClick={() => void onSignOut()}
              >
                <LogOut size={14} />
              </button>
            </>
          ) : (
            <Link to="/auth" className="btn btn-primary btn-sm">
              Sign In / Contribute
            </Link>
          )}
        </nav>

        <button
          type="button"
          className="btn btn-outline btn-sm mobile-menu-btn"
          aria-label="Toggle menu"
          onClick={() => setMobileOpen((prev) => !prev)}
        >
          {mobileOpen ? <X size={18} /> : <Menu size={18} />}
        </button>
      </div>

      {mobileOpen && (
        <div className="mobile-drawer">
          <Link
            to="/"
            className="btn btn-outline btn-sm"
            onClick={() => setMobileOpen(false)}
          >
            Live Directory
          </Link>
          {user ? (
            <>
              <Link
                to="/dashboard"
                className="btn btn-outline btn-sm"
                onClick={() => setMobileOpen(false)}
              >
                <UserCheck size={15} /> My Places
              </Link>
              <Link
                to="/submit"
                className="btn btn-primary btn-sm"
                onClick={() => setMobileOpen(false)}
              >
                <PlusCircle size={15} /> Register Place
              </Link>
              {isAdmin && (
                <Link
                  to="/admin"
                  className="btn btn-accent btn-sm"
                  onClick={() => setMobileOpen(false)}
                >
                  <Shield size={15} /> Admin Desk
                </Link>
              )}
              <button
                type="button"
                className="btn btn-outline btn-sm"
                onClick={() => {
                  setMobileOpen(false);
                  void onSignOut();
                }}
              >
                <LogOut size={15} /> Sign Out ({user.email})
              </button>
            </>
          ) : (
            <Link
              to="/auth"
              className="btn btn-primary btn-sm"
              onClick={() => setMobileOpen(false)}
            >
              Sign In / Contribute
            </Link>
          )}
        </div>
      )}
    </header>
  );
}
