import { useEffect, useState } from 'react';
import { BrowserRouter, Navigate, Route, Routes } from 'react-router-dom';
import { onAuthStateChanged, signOut, User } from 'firebase/auth';
import { auth } from './firebase';
import { Navbar } from './components/Navbar';
import { FooterColophon } from './components/FooterColophon';
import { checkIsAdmin } from './services/registryApi';
import { LandingPage } from './pages/LandingPage';
import { AuthPage } from './pages/AuthPage';
import { DashboardPage } from './pages/DashboardPage';
import { SubmitPlacePage } from './pages/SubmitPlacePage';
import { AdminDashboardPage } from './pages/AdminDashboardPage';
import { PublicSitePage } from './pages/PublicSitePage';

export function App() {
  const [user, setUser] = useState<User | null>(null);
  const [isAdmin, setIsAdmin] = useState(false);
  const [authReady, setAuthReady] = useState(false);

  useEffect(() => {
    return onAuthStateChanged(auth, (nextUser) => {
      setUser(nextUser);
      if (!nextUser) {
        setIsAdmin(false);
        setAuthReady(true);
        return;
      }
      void checkIsAdmin(nextUser)
        .then((admin) => setIsAdmin(admin))
        .finally(() => setAuthReady(true));
    });
  }, []);

  if (!authReady) {
    return (
      <div className="container" style={{ paddingTop: 72, textAlign: 'center' }}>
        <div className="card card-pad" style={{ maxWidth: 380, margin: '0 auto' }}>
          <div className="mono" style={{ fontSize: '0.75rem', color: 'var(--primary)', marginBottom: 6 }}>
            NAKSHA AI REGISTER
          </div>
          Opening Heritage Archive...
        </div>
      </div>
    );
  }

  return (
    <BrowserRouter>
      <div style={{ minHeight: '100vh', display: 'flex', flexDirection: 'column' }}>
        <Navbar
          user={user}
          isAdmin={isAdmin}
          onSignOut={async () => {
            await signOut(auth);
          }}
        />
        <div style={{ flex: 1 }}>
          <Routes>
            <Route path="/" element={<LandingPage />} />
            <Route
              path="/auth"
              element={user ? <Navigate to="/dashboard" replace /> : <AuthPage />}
            />
            <Route
              path="/dashboard"
              element={user ? <DashboardPage user={user} /> : <Navigate to="/auth" replace />}
            />
            <Route
              path="/submit"
              element={user ? <SubmitPlacePage user={user} /> : <Navigate to="/auth" replace />}
            />
            <Route
              path="/submit/:id"
              element={user ? <SubmitPlacePage user={user} /> : <Navigate to="/auth" replace />}
            />
            <Route
              path="/admin"
              element={
                user && isAdmin ? (
                  <AdminDashboardPage user={user} />
                ) : (
                  <Navigate to={user ? '/dashboard' : '/auth'} replace />
                )
              }
            />
            <Route path="/s/:slug" element={<PublicSitePage />} />
            <Route path="*" element={<Navigate to="/" replace />} />
          </Routes>
        </div>
        <FooterColophon />
      </div>
    </BrowserRouter>
  );
}
