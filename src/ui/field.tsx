import { type ComponentProps, type ReactNode, useId } from "react";
import { cx } from "./cx";

const CONTROL =
  "h-9 w-full rounded-lg border border-line-strong bg-canvas px-3 transition hover:border-muted aria-invalid:border-stop";

interface FieldProps {
  readonly label: string;
  readonly error?: string | undefined;
  readonly children: (control: { id: string; className: string; "aria-invalid": boolean; "aria-describedby": string | undefined }) => ReactNode;
}

export function Field({ label, error, children }: FieldProps) {
  const id = useId();
  const errorId = `${id}-error`;
  return (
    <div>
      <label htmlFor={id} className="mb-1.5 block text-muted">
        {label}
      </label>
      {children({ id, className: CONTROL, "aria-invalid": Boolean(error), "aria-describedby": error ? errorId : undefined })}
      {error && (
        <p id={errorId} className="mt-1.5 text-stop">
          {error}
        </p>
      )}
    </div>
  );
}

interface ChoiceProps<T extends string> {
  readonly label: string;
  readonly value: T;
  readonly options: readonly { readonly value: T; readonly label: string; readonly detail?: string }[];
  readonly onChange: (value: T) => void;
}

/** One of a few, all visible. Native radios, so arrow keys and screen readers already work. */
export function Segmented<T extends string>({ label, value, options, onChange }: ChoiceProps<T>) {
  const name = useId();
  return (
    <fieldset className="flex flex-wrap rounded-lg border p-0.5">
      <legend className="sr-only">{label}</legend>
      {options.map((option) => (
        <label
          key={option.value}
          className="flex h-8 flex-1 cursor-pointer items-center justify-center gap-1.5 rounded-md px-2 sm:px-3 whitespace-nowrap text-muted transition hover:text-ink has-checked:bg-selected has-checked:text-ink has-focus-visible:outline-2 has-focus-visible:outline-accent"
        >
          <input
            type="radio"
            name={name}
            value={option.value}
            checked={option.value === value}
            onChange={() => onChange(option.value)}
            className="sr-only"
          />
          {option.label}
          {option.detail && <span className="figures text-xs text-muted">{option.detail}</span>}
        </label>
      ))}
    </fieldset>
  );
}

export function Switch({ label, className, ...rest }: Omit<ComponentProps<"input">, "type"> & { readonly label: string }) {
  return (
    <label className={cx("flex h-9 items-center justify-between rounded-lg px-2.5 transition hover:bg-selected", className)}>
      {label}
      <input type="checkbox" role="switch" className="peer sr-only" {...rest} />
      <span
        aria-hidden
        className="relative h-4.5 w-8 rounded-full bg-line-strong transition peer-checked:bg-accent peer-focus-visible:outline-2 peer-focus-visible:outline-offset-2 peer-focus-visible:outline-accent after:absolute after:top-0.5 after:left-0.5 after:size-3.5 after:rounded-full after:bg-white after:transition peer-checked:after:translate-x-3.5"
      />
    </label>
  );
}
