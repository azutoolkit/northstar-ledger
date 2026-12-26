"use client";

import { keepPreviousData, useQuery, useQueryClient } from "@tanstack/react-query";
import { useCallback, useState } from "react";
import { type Result, fail, ok } from "@/ledger/result";
import type { VendorPayment } from "@/ledger/vendor-tax";
import { taxNumbersOf } from "./accounts";
import { Refused } from "./client";
import { useSession } from "./session";
import { BOOKS_KEY } from "./use-ledger";

/** What went to each vendor in a year. Part of the books, so it is read again after every command. */
export function useVendorTotals(year: number) {
  const { client, actor } = useSession();
  const { data, isError, refetch } = useQuery({
    queryKey: [...BOOKS_KEY, "vendor-totals", actor.id, year], queryFn: () => client.vendorTotals(actor.id, year), placeholderData: keepPreviousData,
  });
  return { totals: data, isFailed: isError && !data, reload: () => void refetch() };
}

export function useVendorPayments(vendorId: string, year: number) {
  const { client, actor } = useSession();
  const { data, isError, refetch } = useQuery({ queryKey: [...BOOKS_KEY, "vendor-payments", actor.id, vendorId, year], queryFn: () => client.vendorPayments(actor.id, vendorId, year) });
  return { payments: data, isFailed: isError && !data, reload: () => void refetch() };
}

const FILES_KEY = ["vendor-tax-files"] as const;

/** Who took out full tax numbers. */
export function useTaxFiles() {
  const { actor } = useSession();
  const { data, isError, refetch } = useQuery({ queryKey: [...FILES_KEY, actor.id], queryFn: taxNumbersOf(actor.id).files });
  return { files: data, isFailed: isError && !data, reload: () => void refetch() };
}

/** Takes out the list of a year with full tax numbers, which adds to who took one. */
export function useFullFile() {
  const { actor } = useSession();
  const queries = useQueryClient();
  return async (year: number, password: string, code: string): Promise<string> => {
    const file = await taxNumbersOf(actor.id).file(year, password, code);
    void queries.invalidateQueries({ queryKey: FILES_KEY });
    return file;
  };
}

/** Says whether a payment was made by card. It may be older than the books on screen, so nothing is checked here first. */
export function useCardMark() {
  const { client, actor } = useSession();
  const queries = useQueryClient();
  const [marking, setMarking] = useState<string | null>(null);
  const mark = useCallback(
    async ({ billId, id }: VendorPayment, byCard: boolean): Promise<Result<void>> => {
      setMarking(id);
      try {
        await client.execute({ key: crypto.randomUUID(), actorId: actor.id, command: { type: "mark_card_payment", billId, paymentId: id, byCard } });
        await queries.invalidateQueries({ queryKey: BOOKS_KEY });
        return ok(undefined);
      } catch (error) {
        return fail("wrong_state", error instanceof Refused ? error.message : "That was not saved. The ledger could not be reached.");
      } finally {
        setMarking(null);
      }
    },
    [client, actor.id, queries],
  );
  return { marking, mark };
}
