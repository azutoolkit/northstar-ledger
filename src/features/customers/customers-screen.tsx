"use client";

import { today } from "@/data/clock";
import { owedByCustomers } from "@/features/shared/owing";
import { Page } from "@/features/shared/page";
import { PartyList } from "@/features/shared/party-list";
import { termsText } from "./customer-terms";

export function CustomersScreen() {
  return (
    <Page title="Customers">
      {(books) => (
        <PartyList
          of="customer"
          href="/customers"
          parties={books.customers.map((customer) => ({ id: customer.id, name: customer.name, detail: termsText(customer), alias: customer.email }))}
          owing={owedByCustomers(books, today())}
          none="You add a customer while writing their first invoice."
        />
      )}
    </Page>
  );
}
