"use client";

import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useCallback, useMemo } from "react";
import { type Connection, connectionsOf, isBank } from "./connections";
import { ON_SERVER, useSession } from "./session";

const KEY = ["connections"] as const;

export function useConnections() {
  const { actor } = useSession();
  const connections = useMemo(() => connectionsOf(actor.id), [actor.id]);
  const queries = useQueryClient();
  const { data, isError, refetch } = useQuery({ queryKey: [...KEY, actor.id], queryFn: connections.list });
  const put = useCallback(
    (changed: Connection) =>
      queries.setQueryData<readonly Connection[]>([...KEY, actor.id], (before) => before?.map((one) => (one.service === changed.service ? changed : one))),
    [queries, actor.id],
  );
  return { connections, list: data, unreachable: isError && !data, reload: refetch, put };
}

/** The bank that sends its lines by itself. Undefined without one, and in a sample. */
export function useConnectedBank(): Connection | undefined {
  const { actor, sample } = useSession();
  const connections = useMemo(() => connectionsOf(actor.id), [actor.id]);
  const { data } = useQuery({ queryKey: [...KEY, actor.id], queryFn: connections.list, enabled: ON_SERVER && !sample });
  return data?.find(({ service, status }) => isBank(service) && status !== "DISCONNECTED");
}
