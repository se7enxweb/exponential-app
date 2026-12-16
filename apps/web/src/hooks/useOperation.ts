// SPDX-License-Identifier: GPL-2.0-or-later
// Feature-set operations (spec section 5.2 Admin), called by the id the site announces in /operations.
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { callOperation, hasOperation } from '../api/discovery';
import { useApp, useSite } from '../state/AppContext';
import { useDiscovery } from './queries';

type Params = Record<string, string | number | boolean | null | undefined>;

export function useOperation<T>(id: string, params: Params = {}, options: { refetchInterval?: number; enabled?: boolean } = {}) {
  const site = useSite();
  const { session } = useApp();
  const discovery = useDiscovery();
  const available = hasOperation(discovery.data, id);
  const query = useQuery<T>({
    queryKey: ['op', site.id, session?.user?.id ?? 'session', id, params],
    queryFn: () => callOperation<T>(site, discovery.data!, id, params),
    enabled: available && (options.enabled ?? true),
    refetchInterval: options.refetchInterval ?? false,
    meta: { persist: false },
  });
  return { ...query, available, discoveryPending: discovery.isPending };
}

export function useOperationMutation<T, V = unknown>(id: string, invalidate: string[] = []) {
  const site = useSite();
  const discovery = useDiscovery();
  const client = useQueryClient();
  return useMutation<T, Error, { params?: Params; body?: V }>({
    mutationFn: ({ params, body }) => callOperation<T>(site, discovery.data!, id, params ?? {}, body),
    onSuccess: () => {
      for (const op of invalidate) void client.invalidateQueries({ predicate: (q) => q.queryKey[0] === 'op' && q.queryKey[3] === op });
    },
  });
}
