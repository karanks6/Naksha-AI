import { useEffect, useState } from 'react';
import { BrowserRouter, Navigate, Route, Routes } from 'react-router-dom';
import { onAuthStateChanged, signOut, User } from 'firebase/auth';
import { auth } from './firebase';
import { Navbar } from './components/Navbar';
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
      <div className="container" style={{ paddingTop: 64, textAlign: 'center' }}>
        <div className="card card-pad" style={{ maxWidth: 360, margin: '0 auto' }}>
          Initializing Naksha AI Register...
        </div>
      </div>
    );
  }

  return (
    <BrowserRouter>
      <Navbar
        user={user}
        isAdmin={isAdmin}
        onSignOut={async () => {
          await signOut(auth);
        }}
      />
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
    </BrowserRouter>
  );
}
