"use client";

import { Plus } from "lucide-react";
import { useRouter } from "next/navigation";
import { today } from "@/data/clock";
import { useLedger } from "@/data/use-ledger";
import { useVendorTotals } from "@/data/use-vendor-totals";
import { owedToVendors } from "@/features/shared/owing";
import { Page } from "@/features/shared/page";
import { PartyList } from "@/features/shared/party-list";
import { useOpenItem } from "@/features/shared/use-open-item";
import type { Books } from "@/ledger/books";
import { type Cents, ZERO, formatMoney } from "@/ledger/money";
import { Button } from "@/ui/button";
import { Drawer } from "@/ui/sheet";
import { useToasts } from "@/ui/toast";
import { NewVendor } from "./new-vendor";

const NEW = "new";

export function VendorsScreen() {
  const { mayChange } = useLedger();
  const { show } = useToasts();
  const router = useRouter();
  const { id, open, close } = useOpenItem("vendor");
  return (
    <Page
      title="Vendors"
      aside={mayChange && (
        <Button onClick={() => open(NEW)}>
          <Plus aria-hidden className="size-4" />
          Add a vendor
        </Button>
      )}
    >
      {(books) => (
        <>
          <Vendors books={books} />
          <Drawer open={id === NEW && mayChange} onClose={close}>
            <NewVendor
              books={books}
              onAdded={(vendor) => {
                show({ text: `${vendor.name} is added` });
                router.replace(`/vendors/${encodeURIComponent(vendor.id)}`);
              }}
            />
          </Drawer>
        </>
      )}
    </Page>
  );
}

const paidText = (paid: Cents): string => (paid > 0 ? `${formatMoney(paid)} paid this year` : "Nothing paid this year");

function Vendors({ books }: { readonly books: Books }) {
  const { totals } = useVendorTotals(Number(today().slice(0, 4)));
  const paid = new Map(totals?.vendors.map((total) => [total.vendorId, total.paid]));
  return (
    <PartyList
      of="vendor"
      href="/vendors"
      parties={books.vendors.map(({ id, name, email }) => ({ id, name, alias: email, ...(totals ? { detail: paidText(paid.get(id) ?? ZERO) } : {}) }))}
      owing={owedToVendors(books, today())}
      none="Add one here, or upload their first bill in the queue."
    />
  );
}
