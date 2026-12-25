"use client";

import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useCallback, useMemo } from "react";
import { type ExportState, exportsOf } from "./exports";
import { useSession } from "./session";
import { BOOKS_KEY } from "./use-ledger";

/** While entries go out one after the other, how far it is. */
const WHILE_SENDING_MS = 4000;
const isSending = ({ live, counts }: ExportState): boolean => live && counts !== undefined && counts.sent + counts.refused + counts.held < counts.all;

/** Part of the books, so it is read again after every command. */
export function useExport() {
  const { actor } = useSession();
  const exports = useMemo(() => exportsOf(actor.id), [actor.id]);
  const queries = useQueryClient();
  const { data, isError, refetch } = useQuery({
    queryKey: [...BOOKS_KEY, "export", actor.id],
    queryFn: exports.state,
    refetchInterval: ({ state }) => (state.data && isSending(state.data) ? WHILE_SENDING_MS : false),
  });
  const changed = useCallback(() => queries.invalidateQueries({ queryKey: BOOKS_KEY }), [queries]);
  return { exports, state: data, unreachable: isError && !data, reload: () => void refetch(), changed };
}
