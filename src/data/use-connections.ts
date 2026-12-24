"use client";

import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useCallback, useMemo } from "react";
import { type Connection, connectionsOf } from "./connections";
import { useSession } from "./session";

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
