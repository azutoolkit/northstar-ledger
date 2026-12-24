"use client";

import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useCallback, useMemo } from "react";
import { type Team, type TeamMember, teamOf } from "./accounts";
import { useSession } from "./session";
import { BOOKS_KEY } from "./use-ledger";

const TEAM_KEY = ["team"] as const;

interface TeamShown {
  readonly team: Team;
  readonly members: readonly TeamMember[] | undefined;
  readonly unreachable: boolean;
  /** Reads the list again, and the books, which name people too. */
  readonly reload: () => Promise<void>;
}

export function useTeam(): TeamShown {
  const { actor } = useSession();
  const team = useMemo(() => teamOf(actor.id), [actor.id]);
  const queries = useQueryClient();
  const { data, isError } = useQuery({ queryKey: [...TEAM_KEY, actor.id], queryFn: team.members });
  const reload = useCallback(async () => {
    await Promise.all([TEAM_KEY, BOOKS_KEY].map((queryKey) => queries.invalidateQueries({ queryKey })));
  }, [queries]);
  return { team, members: data, unreachable: isError && !data, reload };
}
