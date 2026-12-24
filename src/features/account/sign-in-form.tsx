"use client";

import { type FormEvent, useEffect, useState } from "react";
import { accounts } from "@/data/accounts";
import { ON_SERVER } from "@/data/session";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { landingPage } from "./landing";
import { Intro, QuietLink, Trouble } from "./parts";
import { useAsking } from "./use-asking";

/**
 * Where they were going, if anywhere. Only ever a page of this site, whatever the address says. It stays a whole address: the path of
 * "/.//evil.example" alone is "//evil.example", which is another site.
 */
function askedFor(): string | null {
  const next = new URLSearchParams(location.search).get("next");
  const url = next === null ? null : URL.parse(next, location.origin);
  return url?.origin === location.origin ? url.href : null;
}

/** Loads the page anew, so nothing of whoever was here before is left in memory. */
const enter = (start = "/") => location.replace(askedFor() ?? start);

export function SignInForm() {
  const { busy, problem, ask } = useAsking();
  const [needsCode, setNeedsCode] = useState(false);
  const [offersSample, setOffersSample] = useState(false);

  useEffect(() => {
    if (!ON_SERVER) return enter();
    accounts.offersSample().then(setOffersSample, () => undefined);
  }, []);

  if (problem?.code === "code_required" && !needsCode) setNeedsCode(true);

  const submit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const form = new FormData(event.currentTarget);
    const text = (name: string) => String(form.get(name) ?? "");
    if (await ask(() => accounts.signIn(text("email"), text("password"), text("code")))) enter(await landingPage());
  };
  const trySample = async () => {
    if (await ask(accounts.startSample)) enter();
  };

  return (
    <>
      <Intro title="Sign in" />
      <form onSubmit={submit} className="space-y-4">
        <Field label="Email">{(control) => <input {...control} name="email" type="email" autoComplete="username" required autoFocus />}</Field>
        <Field label="Password">{(control) => <input {...control} name="password" type="password" autoComplete="current-password" required />}</Field>
        {needsCode && (
          <Field label="Code from your authenticator app, or a recovery code">
            {(control) => <input {...control} name="code" autoComplete="one-time-code" autoCapitalize="none" spellCheck={false} required autoFocus />}
          </Field>
        )}
        <Trouble problem={problem?.code === "code_required" ? null : problem} />
        <Button type="submit" variant="primary" disabled={busy} className="w-full">
          Sign in
        </Button>
      </form>
      <div className="mt-3">
        <QuietLink href="/forgot-password">Forgot your password?</QuietLink>
      </div>
      {offersSample && (
        <div className="mt-8 border-t pt-6">
          <p className="mb-3 text-pretty text-muted">No account? Look around in a made-up company. You get your own copy.</p>
          <Button onClick={trySample} disabled={busy} className="w-full">
            Try the sample company
          </Button>
        </div>
      )}
    </>
  );
}
