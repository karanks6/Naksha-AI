import { Link, useLocation } from 'react-router-dom';
import { User } from 'firebase/auth';
import { LogOut, PlusCircle, Shield, UserCheck } from 'lucide-react';

interface NavbarProps {
  user: User | null;
  isAdmin: boolean;
  onSignOut: () => Promise<void>;
}

export function Navbar({ user, isAdmin, onSignOut }: NavbarProps) {
  const location = useLocation();

  return (
    <header className="navbar no-print">
      <div className="container navbar-inner">
        <Link to="/" className="brand">
          <span className="brand-mark">N</span>
          <span>
            Naksha AI Register
            <span className="brand-sub">Heritage Signboard &amp; QR Portal</span>
          </span>
        </Link>

        <nav className="nav-links">
          <Link
            to="/"
            className={`btn btn-sm ${
              location.pathname === '/' ? 'btn-tonal' : 'btn-outline'
            }`}
          >
            Live Directory
          </Link>

          {user ? (
            <>
              <Link
                to="/dashboard"
                className={`btn btn-sm ${
                  location.pathname === '/dashboard' ? 'btn-tonal' : 'btn-outline'
                }`}
              >
                <UserCheck size={15} /> My Places
              </Link>
              <Link to="/submit" className="btn btn-primary btn-sm">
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
                  <Shield size={15} /> Admin Review
                </Link>
              )}
              <button
                type="button"
                className="btn btn-outline btn-sm"
                title={`Signed in as ${user.email}`}
                onClick={() => void onSignOut()}
              >
                <LogOut size={15} /> Sign Out
              </button>
            </>
          ) : (
            <Link to="/auth" className="btn btn-primary btn-sm">
              Sign In / Register Place
            </Link>
          )}
        </nav>
      </div>
    </header>
  );
}
