import { useCallback, useState } from "react";
import { AccountRefused, SignedOut } from "@/data/accounts";

export interface Problem {
  readonly code: string;
  readonly message: string;
}

const problemIn = (error: unknown): Problem =>
  error instanceof AccountRefused
    ? { code: error.code, message: error.message }
    : error instanceof SignedOut
      ? { code: "signed_out", message: error.message }
      : { code: "unreachable", message: "The server could not be reached. Try again." };

/** One request at a time, with what went wrong with the last one. */
export function useAsking() {
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<Problem | null>(null);
  const ask = useCallback(async (asking: () => Promise<void>): Promise<boolean> => {
    setBusy(true);
    setProblem(null);
    try {
      await asking();
      return true;
    } catch (error) {
      setProblem(problemIn(error));
      return false;
    } finally {
      setBusy(false);
    }
  }, []);
  return { busy, problem, ask };
}
