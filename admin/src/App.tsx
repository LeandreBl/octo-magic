import { onAuthStateChanged, type User } from "firebase/auth";
import { LayoutDashboard, LogIn, LogOut, Users } from "lucide-react";
import { useEffect, useState, type ReactNode } from "react";
import { BrowserRouter, Link, NavLink, Outlet, Route, Routes } from "react-router-dom";
import { api, ApiError } from "./api";
import { auth, logout, signIn } from "./firebase";
import { DashboardPage } from "./pages/Dashboard";
import { PlayerPage } from "./pages/Player";
import { PlayersPage } from "./pages/Players";
import { toastError, Toasts } from "./toast";

// On /admin of the game's host, or the root of its own host (ADMIN_HOST).
const BASE = /^\/admin(\/|$)/.test(location.pathname) ? "/admin" : "/";

export function App() {
  return (
    <>
      <Gate />
      <Toasts />
    </>
  );
}

type Access = "loading" | "out" | "denied" | "admin";

/** Google sign-in, then the server says whether this account is an admin. */
function Gate() {
  const [user, setUser] = useState<User | null>(null);
  const [access, setAccess] = useState<Access>("loading");

  useEffect(
    () =>
      onAuthStateChanged(auth, async (next) => {
        setUser(next);
        if (!next) return setAccess("out");
        setAccess("loading");
        try {
          await api.me();
          setAccess("admin");
        } catch (err) {
          if (err instanceof ApiError && err.status === 403) return setAccess("denied");
          toastError(err);
          setAccess("out");
        }
      }),
    [],
  );

  if (access === "loading") return <main className="centered"><span className="spinner" /></main>;
  if (access === "out") {
    return (
      <Centered>
        <button className="gold" onClick={() => signIn().catch(toastError)}>
          <LogIn size={18} /> Se connecter avec Google
        </button>
      </Centered>
    );
  }
  if (access === "denied") {
    return (
      <Centered>
        <p className="alert">
          {user?.email} n'est pas administrateur (ADMIN_EMAILS{user?.emailVerified ? "" : ", e-mail non vérifié"}).
        </p>
        <button onClick={() => void logout()}><LogOut size={18} /> Se déconnecter</button>
      </Centered>
    );
  }
  return (
    <BrowserRouter basename={BASE}>
      <Routes>
        <Route element={<Layout email={user?.email ?? ""} />}>
          <Route path="/" element={<DashboardPage />} />
          <Route path="/players" element={<PlayersPage />} />
          <Route path="/players/:uid" element={<PlayerPage />} />
          <Route path="*" element={<p className="muted">Page introuvable. <Link to="/">Retour</Link></p>} />
        </Route>
      </Routes>
    </BrowserRouter>
  );
}

function Brand() {
  return (
    <div className="brand">
      <img src="/assets/icon.png" alt="" width={36} height={36} />
      <span>Octo Magic</span>
      <small>admin</small>
    </div>
  );
}

function Centered({ children }: { children: ReactNode }) {
  return (
    <main className="centered">
      <section className="panel login">
        <Brand />
        <h1>Panneau d'administration</h1>
        {children}
      </section>
    </main>
  );
}

function Layout({ email }: { email: string }) {
  return (
    <div className="layout">
      <nav>
        <Brand />
        <NavLink to="/" end><LayoutDashboard size={18} /> Tableau de bord</NavLink>
        <NavLink to="/players"><Users size={18} /> Joueurs</NavLink>
        <div className="grow" />
        <div className="me">
          <span title={email}>{email}</span>
          <button className="icon" title="Se déconnecter" onClick={() => void logout()}><LogOut size={18} /></button>
        </div>
      </nav>
      <main>
        <Outlet />
      </main>
    </div>
  );
}
