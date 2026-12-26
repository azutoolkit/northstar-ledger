import { type BillPayment } from "./bank";
import { type Books, type Vendor, findById } from "./books";
import { isEmail } from "./company";
import { readAddress } from "./letterhead";
import { cleanName, findCompany, plainLine } from "./names";
import { type Result, fail, ok } from "./result";

/** Which form a vendor gets at the end of a year. Missing while nobody has decided. */
export type TaxForm = "NONE" | "SERVICES" | "RENT";

/** How a vendor is reached, and how long a bill of theirs may take. */
export type VendorContact = Pick<Vendor, "termsDays" | "email" | "phone" | "address">;

/** Who a company buys from. None of these posts anything. */
export type VendorCommand =
  | { readonly type: "add_vendor"; readonly vendor: Pick<Vendor, "id" | "name"> & VendorContact }
  /** The name stays: bills that are uploaded are recognized by it. */
  | ({ readonly type: "change_vendor"; readonly vendorId: string } & VendorContact)
  | { readonly type: "change_vendor_tax"; readonly vendorId: string; readonly form?: TaxForm; readonly legalName?: string }
  /** Whoever settles payments by card reports them, so they are on nobody else's form. */
  | { readonly type: "mark_card_payment"; readonly billId: string; readonly paymentId: string; readonly byCard: boolean };

export type VendorOutcome =
  | { readonly kind: "vendor_added" | "vendor_changed"; readonly vendor: Vendor }
  | { readonly kind: "payment_marked"; readonly payment: BillPayment };

const LONGEST = { name: 200, phone: 40 } as const;
const ID = /^[A-Za-z0-9-]{1,64}$/;

type Applied = Result<{ books: Books; outcome: VendorOutcome }>;

export function applyVendorCommand(books: Books, command: VendorCommand): Applied {
  switch (command.type) {
    case "add_vendor":
      return addVendor(books, command.vendor);
    case "change_vendor":
      return changeVendor(books, command.vendorId, (vendor) => {
        const contact = readContact(command);
        return contact.ok ? ok({ ...withoutContact(vendor), ...contact.value }) : contact;
      });
    case "change_vendor_tax":
      return changeVendor(books, command.vendorId, (vendor) => changeTax(vendor, command));
    case "mark_card_payment":
      return markPayment(books, command);
  }
}

function withoutContact(vendor: Vendor): Vendor {
  const { termsDays: _termsDays, email: _email, phone: _phone, address: _address, ...rest } = vendor;
  return rest;
}

function readContact({ termsDays, email: typedEmail, phone: typedPhone, address }: VendorContact): Result<VendorContact> {
  const email = typedEmail?.trim().toLowerCase();
  const phone = typedPhone?.trim() ? plainLine(typedPhone, LONGEST.phone) : "";
  if (termsDays !== undefined && !(Number.isInteger(termsDays) && termsDays >= 0 && termsDays <= 365)) return fail("invalid_input", "Bills are due after 0 to 365 days.");
  if (email && !isEmail(email)) return fail("invalid_input", "This is not an email address.");
  if (phone === null || (phone && !/\d/.test(phone))) return fail("invalid_input", "This is not a phone number.");
  const lines = readAddress(address);
  return lines.ok ? ok({ ...(termsDays === undefined ? {} : { termsDays }), ...(email ? { email } : {}), ...(phone ? { phone } : {}), ...lines.value }) : lines;
}

function addVendor(books: Books, { id, name: typed, ...given }: Extract<VendorCommand, { type: "add_vendor" }>["vendor"]): Applied {
  const name = cleanName(typed, LONGEST.name);
  if (!ID.test(id) || findById(books.vendors, id)) return fail("invalid_input", "This vendor cannot be added again.");
  if (name === null) return fail("invalid_input", "Give the vendor a name, without a link.");
  // Their next bill would be put with the one that is there.
  const known = findCompany(books.vendors, name);
  if (known) return fail("invalid_input", `${known.name} is a vendor already.`);
  const contact = readContact(given);
  if (!contact.ok) return contact;
  // The account on their first bill has to be confirmed, like any changed one.
  const vendor: Vendor = { id, name, bankLast4: "", bankChanges: [], ...contact.value };
  return ok({ books: { ...books, vendors: [...books.vendors, vendor] }, outcome: { kind: "vendor_added", vendor } });
}

function changeVendor(books: Books, id: string, change: (vendor: Vendor) => Result<Vendor>): Applied {
  const known = findById(books.vendors, id);
  if (!known) return fail("not_found", "This vendor is not in these books.");
  const changed = change(known);
  if (!changed.ok) return changed;
  const vendor = changed.value;
  return ok({ books: { ...books, vendors: books.vendors.map((other) => (other.id === id ? vendor : other)) }, outcome: { kind: "vendor_changed", vendor } });
}

/** Whether a tax number is kept for them. */
export const getsForm = ({ taxForm }: Pick<Vendor, "taxForm">): boolean => taxForm === "SERVICES" || taxForm === "RENT";

function changeTax(vendor: Vendor, { form, legalName: typed }: Extract<VendorCommand, { type: "change_vendor_tax" }>): Result<Vendor> {
  const legalName = typed?.trim() ? plainLine(typed, LONGEST.name) : "";
  if (legalName === null) return fail("invalid_input", `A legal name has up to ${LONGEST.name} characters.`);
  const { taxForm: _taxForm, legalName: _legalName, taxNumberKind, taxNumberLast4, ...rest } = vendor;
  const decided = { ...rest, ...(form ? { taxForm: form } : {}), ...(legalName ? { legalName } : {}) };
  // Without a form there is no reason to keep the number.
  return ok(getsForm(decided) ? { ...decided, ...(taxNumberKind && taxNumberLast4 ? { taxNumberKind, taxNumberLast4 } : {}) } : decided);
}

function markPayment(books: Books, { billId, paymentId, byCard }: Extract<VendorCommand, { type: "mark_card_payment" }>): Applied {
  const known = findById(books.billPayments, paymentId);
  if (!known || known.billId !== billId) return fail("not_found", "This payment is not on the bill.");
  if (known.via) return fail("wrong_state", "This payment was sent to a bank account, so it was not by card.");
  if (known.returnedOn) return fail("wrong_state", "This payment came back already.");
  const { byCard: _byCard, ...rest } = known;
  const payment: BillPayment = byCard ? { ...rest, byCard: true } : rest;
  return ok({ books: { ...books, billPayments: books.billPayments.map((other) => (other.id === paymentId ? payment : other)) }, outcome: { kind: "payment_marked", payment } });
}
