"use client";

import { type FormEvent, useState } from "react";
import { accounts } from "@/data/accounts";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { Intro, QuietLink, Trouble } from "./parts";
import { useAsking } from "./use-asking";

export function ForgotForm() {
  const { busy, problem, ask } = useAsking();
  const [sentTo, setSentTo] = useState<string | null>(null);

  const submit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const email = String(new FormData(event.currentTarget).get("email") ?? "");
    if (await ask(() => accounts.forgot(email))) setSentTo(email);
  };

  if (sentTo) {
    return (
      <div role="status">
        <Intro title="Look in your email">If {sentTo} has an account, a link to choose a new password is on its way. It works for an hour.</Intro>
        <QuietLink href="/sign-in">Back to sign in</QuietLink>
      </div>
    );
  }
  return (
    <>
      <Intro title="Forgot your password?">We send you a link to choose a new one.</Intro>
      <form onSubmit={submit} className="space-y-4">
        <Field label="Email">{(control) => <input {...control} name="email" type="email" autoComplete="username" required autoFocus />}</Field>
        <Trouble problem={problem} />
        <Button type="submit" variant="primary" disabled={busy} className="w-full">
          Send the link
        </Button>
      </form>
      <div className="mt-3">
        <QuietLink href="/sign-in">Back to sign in</QuietLink>
      </div>
    </>
  );
}
