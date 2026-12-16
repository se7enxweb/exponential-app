// SPDX-License-Identifier: GPL-2.0-or-later
// Routes of spec section 3.3.
import { lazy, Suspense, useEffect, useState, type ReactNode } from 'react';
import { createBrowserRouter, Navigate, RouterProvider, useParams } from 'react-router';
import { AppShell } from './components/AppShell';
import { TextSkeleton } from './components/States';
import { useApp } from './state/AppContext';
import { Browse } from './pages/reader/Browse';
import { ContentView } from './pages/reader/ContentView';
import { Home } from './pages/reader/Home';
import { Search } from './pages/reader/Search';
import { Saved } from './pages/reader/Saved';
import { NotFound } from './pages/NotFound';
import { OAuthCallback } from './pages/OAuthCallback';
import { SignIn } from './pages/SignIn';
import { AddSiteRoute } from './pages/AddSiteRoute';
import { ModeGate } from './pages/Gate';

const Settings = lazy(() => import('./pages/Settings').then((m) => ({ default: m.Settings })));
const About = lazy(() => import('./pages/About').then((m) => ({ default: m.About })));
const EditorRoutes = lazy(() => import('./pages/editor/EditorRoutes'));
const AdminRoutes = lazy(() => import('./pages/admin/AdminRoutes'));

function Lazy({ children }: { children: ReactNode }) {
  return <Suspense fallback={<div className="page page-narrow"><TextSkeleton lines={4} /></div>}>{children}</Suspense>;
}

function SwitchSite() {
  const { siteId } = useParams();
  const { sites, site, selectSite } = useApp();
  const known = !!siteId && sites.some((s) => s.id === siteId);
  useEffect(() => {
    if (known && siteId) selectSite(siteId);
  }, [known, siteId, selectSite]);
  if (!known) return <NotFound />;
  return site?.id === siteId ? <Navigate to="/" replace /> : null;
}

export function createRouter() {
  return createBrowserRouter(
    [
      {
        element: <AppShell />,
        children: [
          { index: true, element: <Home /> },
          { path: 's/:siteId', element: <SwitchSite /> },
          { path: 'browse', element: <Browse /> },
          { path: 'browse/:locationId', element: <Browse /> },
          { path: 'content/:contentId', element: <ContentView /> },
          { path: 'location/:locationId', element: <ContentView /> },
          { path: 'path/*', element: <ContentView /> },
          { path: 'search', element: <Search /> },
          { path: 'saved', element: <Saved /> },
          { path: 'settings', element: <Lazy><Settings /></Lazy> },
          { path: 'about', element: <Lazy><About /></Lazy> },
          { path: 'signin', element: <SignIn /> },
          { path: 'add-site', element: <AddSiteRoute /> },
          { path: 'oauth/callback', element: <OAuthCallback /> },
          { path: 'edit/*', element: <ModeGate mode="editor"><Lazy><EditorRoutes /></Lazy></ModeGate> },
          { path: 'admin/*', element: <ModeGate mode="admin"><Lazy><AdminRoutes /></Lazy></ModeGate> },
          { path: '*', element: <NotFound /> },
        ],
      },
    ],
    { basename: import.meta.env.BASE_URL.replace(/\/$/, '') || '/' },
  );
}

export function App() {
  const { site, config } = useApp();
  const [router] = useState(createRouter);
  if (!site) {
    return (
      <main className="page page-narrow">
        <h1 className="t-title1">{config.app.name}</h1>
        <p>No site is configured. Add one to sites.list in app.config.json.</p>
      </main>
    );
  }
  return <RouterProvider router={router} />;
}
