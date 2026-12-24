"use client";

import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { useEffect, useState } from "react";
import type { Slice } from "@/ledger/books";
import { MIN_SEARCH } from "@/ledger/search";
import { EMPTY } from "@/ledger/working-set";
import { useLedger } from "./use-ledger";

/** Long enough to skip the letters in the middle of a word. */
const PAUSE_MS = 150;

interface Search {
  readonly found: Slice;
  readonly state: "ready" | "searching" | "failed";
}

/** Looks through everything in the books, back to the first day. What was found before stays until there is more. */
export function useSearch(text: string): Search {
  const { search } = useLedger();
  const wanted = text.trim();
  const [asked, setAsked] = useState("");
  useEffect(() => {
    const timer = setTimeout(() => setAsked(wanted), PAUSE_MS);
    return () => clearTimeout(timer);
  }, [wanted]);

  const isLongEnough = wanted.length >= MIN_SEARCH;
  const { data, isError, isFetching } = useQuery({
    queryKey: ["search", asked],
    queryFn: () => search(asked),
    enabled: asked.length >= MIN_SEARCH,
    placeholderData: keepPreviousData,
  });
  if (!isLongEnough) return { found: EMPTY, state: "ready" };
  return { found: data ?? EMPTY, state: isFetching || asked !== wanted ? "searching" : isError ? "failed" : "ready" };
}
