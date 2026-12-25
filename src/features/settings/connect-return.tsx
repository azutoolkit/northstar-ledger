"use client";

import { useEffect, useRef, useState } from "react";
import { AccountRefused, SignedOut, accounts } from "@/data/accounts";
import { connectionsOf, isAccounting, isBank } from "@/data/connections";
import { Intro, QuietLink } from "@/features/account/parts";

const SETTINGS = "/settings/connections#connections";

/** What to say when somebody comes back without a connection. */
const problemIn = (error: unknown): string =>
  error instanceof SignedOut
    ? "You were signed out meanwhile. Sign in, then connect it again."
    : error instanceof AccountRefused
      ? error.message
      : "The server could not be reached. Connect it again.";

/** Hands over the answer somebody brings back from a service, as the person who went there. */
export function ConnectReturn() {
  const isDone = useRef(false);
  const [problem, setProblem] = useState<string | null>(null);

  useEffect(() => {
    // The answer works once.
    if (isDone.current) return;
    isDone.current = true;
    const answer = new URLSearchParams(location.search);
    history.replaceState(null, "", location.pathname);
    const [state, code] = [answer.get("state"), answer.get("code") ?? undefined];
    const finish = async () => {
      if (!state || answer.has("error")) return setProblem("Nothing was connected, because access was not allowed.");
      const { person } = await accounts.session();
      const { service, status } = await connectionsOf(person.id).finish(state, code, answer.get("realmId") ?? undefined);
      // The accounts come next, unless a company has to be chosen first.
      const next = status === "CHOOSING" ? "/settings/connections#accounting" : "/export";
      location.replace(isAccounting(service) ? next : isBank(service) ? "/settings/connections#bank" : SETTINGS);
    };
    finish().catch((error: unknown) => setProblem(problemIn(error)));
  }, []);

  if (!problem) return <p role="status" className="text-muted">Connecting your account</p>;
  return (
    <>
      <Intro title="This is not connected">{problem}</Intro>
      <QuietLink href={SETTINGS}>Back to settings</QuietLink>
    </>
  );
}
