// SPDX-License-Identifier: GPL-2.0-or-later
import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { QueryClient } from '@tanstack/react-query';
import { PersistQueryClientProvider } from '@tanstack/react-query-persist-client';
import { createSyncStoragePersister } from '@tanstack/query-sync-storage-persister';
import { App } from './App';
import { loadConfig } from './config/config';
import { AppProvider } from './state/AppContext';
import { ToastProvider } from './components/Toast';
import { AppError } from './api/errors';
import './theme/tokens.generated.css';
import './theme/global.css';

const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      staleTime: 60_000,
      gcTime: 24 * 3600 * 1000,
      // reads only; never retry errors the user must act on (spec section 15)
      retry: (count, error) => count < 2 && error instanceof AppError && (error.kind === 'network' || error.kind === 'server'),
      refetchOnWindowFocus: true,
      networkMode: 'offlineFirst',
    },
    mutations: { retry: false, networkMode: 'online' },
  },
});

const persister = createSyncStoragePersister({ storage: window.localStorage, key: 'exp.query-cache', throttleTime: 2000 });

// a deep link that went through the 404 page of GitHub Pages (pages-root/404.html): restore its path
const redirected = new URLSearchParams(window.location.search).get('__path');
if (redirected?.startsWith('/')) {
  window.history.replaceState(null, '', `${import.meta.env.BASE_URL.replace(/\/$/, '')}${redirected}`);
}

void loadConfig().then((config) => {
  createRoot(document.getElementById('root')!).render(
    <StrictMode>
      <PersistQueryClientProvider
        client={queryClient}
        persistOptions={{
          persister,
          maxAge: 7 * 24 * 3600 * 1000,
          buster: __APP_VERSION__,
          // only anonymous reads are kept across reloads (spec sections 8 and 16)
          dehydrateOptions: { shouldDehydrateQuery: (q) => q.state.status === 'success' && q.meta?.persist === true },
        }}
      >
        <AppProvider config={config}>
          <ToastProvider>
            <App />
          </ToastProvider>
        </AppProvider>
      </PersistQueryClientProvider>
    </StrictMode>,
  );
});
