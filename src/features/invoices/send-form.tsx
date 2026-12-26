"use client";

import { type FormEvent, useState } from "react";
import { type Asking, useWork } from "@/data/use-work";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { useToasts } from "@/ui/toast";

const LONGEST_MESSAGE = 1000;

interface SendFormProps {
  /** Where the customer usually gets mail. */
  readonly email: string | undefined;
  /** "Invoice 1001" */
  readonly label: string;
  /** What the mail says when nothing is typed. */
  readonly example: string;
  /** "invoice", for the button. */
  readonly what: string;
  readonly onSend: (typed: { readonly email: string; readonly message: string }) => Asking<unknown>;
  readonly onDone: () => void;
}

/** Who something goes to, and what is said with it. */
export function SendForm({ email: usual = "", label, example, what, onSend, onDone }: SendFormProps) {
  const work = useWork();
  const { show } = useToasts();
  const [email, setEmail] = useState(usual);
  const [message, setMessage] = useState("");
  const [isBusy, setIsBusy] = useState(false);
  const [problem, setProblem] = useState<string>();

  const send = async (event: FormEvent) => {
    event.preventDefault();
    if (!work) return;
    setIsBusy(true);
    setProblem(undefined);
    const result = await work.ask(onSend({ email, message }));
    setIsBusy(false);
    if (!result.ok) return setProblem(result.error.message);
    show({ text: `${label} is on its way to ${email.trim()}` });
    onDone();
  };

  return (
    <form noValidate onSubmit={(event) => void send(event)} className="space-y-3">
      <Field label="To" error={problem}>
        {(control) => <input {...control} type="email" autoComplete="off" maxLength={254} autoFocus={!email} placeholder="billing@customer.com" value={email} onChange={(event) => setEmail(event.target.value)} />}
      </Field>
      <Field label="Message, if you like">
        {({ className, ...control }) => (
          <textarea {...control} rows={2} maxLength={LONGEST_MESSAGE} placeholder={example} value={message} onChange={(event) => setMessage(event.target.value)} className={`${className} field-text max-h-40`} />
        )}
      </Field>
      <div className="flex justify-end gap-2">
        <Button variant="ghost" onClick={onDone}>Cancel</Button>
        <Button type="submit" variant="primary" disabled={isBusy || !email.trim()}>{isBusy ? "Sending" : `Send ${what}`}</Button>
      </div>
    </form>
  );
}
