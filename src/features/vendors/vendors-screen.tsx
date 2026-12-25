"use client";

import { today } from "@/data/clock";
import { owedToVendors } from "@/features/shared/owing";
import { Page } from "@/features/shared/page";
import { PartyList } from "@/features/shared/party-list";

export function VendorsScreen() {
  return (
    <Page title="Vendors">
      {(books) => (
        <PartyList of="vendor" href="/vendors" parties={books.vendors} owing={owedToVendors(books, today())} none="A vendor appears here with their first bill." />
      )}
    </Page>
  );
}
