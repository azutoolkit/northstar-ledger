import { Field } from "@/ui/field";

interface CodeFieldProps {
  readonly value: string;
  readonly onChange: (code: string) => void;
  readonly autoFocus?: boolean;
}

/** For whoever uses an authenticator app, before something a stolen session must not be enough for. */
export function CodeField({ value, onChange, autoFocus = false }: CodeFieldProps) {
  return (
    <Field label="Code from your authenticator app">
      {({ className, ...control }) => (
        <input {...control} autoFocus={autoFocus} inputMode="numeric" autoComplete="one-time-code" maxLength={24} value={value} onChange={(event) => onChange(event.target.value)} className={`${className} figures`} />
      )}
    </Field>
  );
}
