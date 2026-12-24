"use client";

import { type FormEvent, useEffect, useRef, useState } from "react";
import { AccountRefused, type LinkShown, accounts } from "@/data/accounts";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { landingPage } from "./landing";
import { Intro, QuietLink, SHORTEST_PASSWORD, Trouble } from "./parts";
import { useAsking } from "./use-asking";

type Looking = { readonly state: "looking" | "gone" | "unreachable" } | { readonly state: "good"; readonly link: LinkShown };

/** The token is in the part of the address that browsers never send, and leaves the address once it is read. */
export function ChoosePasswordForm() {
  const token = useRef("");
  const { busy, problem, ask } = useAsking();
  const [looking, setLooking] = useState<Looking>({ state: "looking" });
  const [needsSignIn, setNeedsSignIn] = useState(false);

  useEffect(() => {
    if (location.hash) {
      token.current = location.hash.slice(1);
      history.replaceState(null, "", location.pathname);
    }
    const seen = token.current ? accounts.lookAtLink(token.current) : Promise.reject(new AccountRefused("link_gone", ""));
    seen.then(
      (link) => setLooking({ state: "good", link }),
      (error: unknown) => setLooking({ state: error instanceof AccountRefused && error.code === "link_gone" ? "gone" : "unreachable" }),
    );
    // Another link opened in the same tab changes only the part after `#`, which loads nothing by itself.
    const reload = () => location.reload();
    addEventListener("hashchange", reload);
    return () => removeEventListener("hashchange", reload);
  }, []);

  const submit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const password = String(new FormData(event.currentTarget).get("password") ?? "");
    await ask(async () => {
      if (await accounts.useLink(token.current, password)) location.replace(await landingPage());
      else setNeedsSignIn(true);
    });
  };

  if (looking.state === "looking") return <p role="status" className="text-muted">Looking at your link</p>;
  if (looking.state === "unreachable") return <Intro title="This did not load">The server could not be reached. Open the link in your email again.</Intro>;
  if (looking.state !== "good" || problem?.code === "link_gone") {
    return (
      <>
        <Intro title="This link no longer works">It was used already, or it has expired. If you have an account, you can ask for a new one. If you were invited, ask whoever invited you.</Intro>
        <QuietLink href="/forgot-password">Send me a new link</QuietLink>
      </>
    );
  }
  if (needsSignIn) {
    return (
      <>
        <Intro title="Your password is changed">Sign in with it and a code from your authenticator app.</Intro>
        <QuietLink href="/sign-in">Sign in</QuietLink>
      </>
    );
  }
  const { kind, name, email, company } = looking.link;
  const isInvited = kind === "INVITATION";
  return (
    <>
      <Intro title={isInvited ? `Join ${company}` : "Choose a new password"}>
        {isInvited ? `${name}, you have been invited to keep these books. Choose a password to begin.` : "This signs you out everywhere else."}
      </Intro>
      <form onSubmit={submit} className="space-y-4">
        <Field label="Email">{(control) => <input {...control} value={email} type="email" autoComplete="username" readOnly />}</Field>
        <Field label={`Password, at least ${SHORTEST_PASSWORD} characters`}>
          {(control) => <input {...control} name="password" type="password" autoComplete="new-password" minLength={SHORTEST_PASSWORD} required autoFocus />}
        </Field>
        <Trouble problem={problem} />
        <Button type="submit" variant="primary" disabled={busy} className="w-full">
          {isInvited ? "Join" : "Change password"}
        </Button>
      </form>
    </>
  );
}
