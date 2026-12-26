"use client";

import Link from "next/link";
import { useMemo, useState } from "react";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { EmptyState } from "@/ui/states";
import { Money } from "./money";
import { type OwingBy, owingOf } from "./owing";

const PAGE = 50;

interface Party {
  readonly id: string;
  readonly name: string;
  readonly detail?: string;
  /** What else they are found by. */
  readonly alias?: string | undefined;
}

interface PartyListProps {
  /** "vendor" */
  readonly of: string;
  /** "/vendors" */
  readonly href: string;
  readonly parties: readonly Party[];
  readonly owing: OwingBy;
  /** What to say while there is nobody. */
  readonly none: string;
}

/** Vendors or customers by name, with what is open between them and the company. */
export function PartyList({ of, href, parties, owing, none }: PartyListProps) {
  const [wanted, setWanted] = useState("");
  const [shown, setShown] = useState(PAGE);
  const found = useMemo(() => {
    const text = wanted.trim().toLowerCase();
    return parties.filter(({ name, alias }) => name.toLowerCase().includes(text) || alias?.toLowerCase().includes(text)).toSorted((a, b) => a.name.localeCompare(b.name));
  }, [parties, wanted]);
  if (parties.length === 0) return <EmptyState title={`No ${of}s yet`}>{none}</EmptyState>;
  return (
    <>
      <div className="mb-4 max-w-sm px-3">
        <Field label={`Find a ${of}`}>
          {(control) => (
            <input
              {...control} type="search" autoComplete="off" value={wanted}
              onChange={(event) => {
                setWanted(event.target.value);
                setShown(PAGE);
              }}
            />
          )}
        </Field>
      </div>
      <p role="status" className="px-3 text-muted empty:hidden">{found.length === 0 ? `No ${of} is called that.` : ""}</p>
      <ul>
        {found.slice(0, shown).map((party) => (
          <li key={party.id} className="border-b last:border-b-0">
            <Row href={`${href}/${encodeURIComponent(party.id)}`} of={of} party={party} owing={owing} />
          </li>
        ))}
      </ul>
      {found.length > shown && (
        <div className="py-6 text-center">
          <Button variant="ghost" onClick={() => setShown(shown + PAGE)}>Show more</Button>
        </div>
      )}
    </>
  );
}

function Row({ of, href, party: { id, name, detail }, owing }: { readonly of: PartyListProps["of"]; readonly href: string; readonly party: Party; readonly owing: OwingBy }) {
  const { owed, late, credit } = owingOf(owing, id);
  return (
    <Link href={href} className="grid min-h-16 grid-cols-[1fr_auto] items-center gap-x-6 rounded-lg px-3 py-3 transition -outline-offset-2 hover:bg-hover focus-visible:bg-hover active:bg-selected">
      <span className="min-w-0">
        <span className="block truncate font-medium">{name}</span>
        {detail && <span className="mt-0.5 block truncate text-muted">{detail}</span>}
      </span>
      <span className="text-right">
        {owed > 0 ? <Money amount={owed} className="block text-base font-medium" /> : credit === 0 && <span className="text-muted">Nothing open</span>}
        {late > 0 && <span className="mt-0.5 block text-stop"><Money amount={late} /> late</span>}
        {credit > 0 && <span className="mt-0.5 block text-muted"><Money amount={credit} /> in {of === "customer" ? "deposits" : "credits"}</span>}
      </span>
    </Link>
  );
}
