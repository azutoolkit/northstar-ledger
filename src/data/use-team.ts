"use client";

import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useCallback } from "react";
import { type TeamMember, team } from "./accounts";
import { BOOKS_KEY } from "./use-ledger";

const TEAM_KEY = ["team"] as const;

interface Team {
  readonly members: readonly TeamMember[] | undefined;
  readonly unreachable: boolean;
  /** Reads the list again, and the books, which name people too. */
  readonly reload: () => Promise<void>;
}

export function useTeam(): Team {
  const queries = useQueryClient();
  const { data, isError } = useQuery({ queryKey: TEAM_KEY, queryFn: team.members });
  const reload = useCallback(async () => {
    await Promise.all([TEAM_KEY, BOOKS_KEY].map((queryKey) => queries.invalidateQueries({ queryKey })));
  }, [queries]);
  return { members: data, unreachable: isError && !data, reload };
}
