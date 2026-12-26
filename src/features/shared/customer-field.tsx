import type { Customer } from "@/ledger/invoices";
import { Field } from "@/ui/field";

interface CustomerFieldProps {
  readonly label: string;
  /** What it says while nobody is chosen. */
  readonly none: string;
  readonly customers: readonly Customer[];
  readonly value: string;
  readonly onChange: (customerId: string) => void;
}

export function CustomerField({ label, none, customers, value, onChange }: CustomerFieldProps) {
  return (
    <Field label={label}>
      {(control) => (
        <select {...control} value={value} onChange={(event) => onChange(event.target.value)}>
          <option value="">{none}</option>
          {customers.toSorted((a, b) => a.name.localeCompare(b.name)).map(({ id, name }) => <option key={id} value={id}>{name}</option>)}
        </select>
      )}
    </Field>
  );
}
