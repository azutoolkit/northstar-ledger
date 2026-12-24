"use client";

import { useQuery } from "@tanstack/react-query";
import { useSession } from "./session";

export const OPENING_KEY = ["opening"] as const;

/** Null for whoever may not bring any along: only owners may, and only the server can. */
export function useOpening() {
  const { client, actor } = useSession();
  const work = actor.access === "OWNER" ? client.work : undefined;
  const { data, isError, refetch } = useQuery({ queryKey: [...OPENING_KEY, actor.id], queryFn: () => work?.opening(actor.id), enabled: work !== undefined });
  return work ? { state: data, unreachable: isError && !data, reload: () => void refetch() } : null;
}
