import { describe, expect, it } from "vitest";
import { sampleBooks } from "@/data/seed";
import { NOW } from "@/data/clock";
import { type Books, type Vendor, findById } from "./books";
import { type Command, applyCommand } from "./commands";
import { findCompany } from "./names";

const run = (command: Command, books: Books = sampleBooks()) => applyCommand(books, command, { actorId: "tom", now: NOW });
const vendorIn = (books: Books, id: string): Vendor => {
  const vendor = findById(books.vendors, id);
  if (!vendor) throw new Error(`No vendor ${id}`);
  return vendor;
};

describe("vendors", () => {
  it("are added by hand, without bank details", () => {
    const added = run({ type: "add_vendor", vendor: { id: "v-1", name: "  Ada   Quist ", termsDays: 14, email: " Ada@Quist.example ", phone: " +1 (503) 555-0142 ", address: " 1 Mill Lane \n\n Salem, OR " } });
    if (!added.ok) throw new Error(added.error.message);
    expect(vendorIn(added.value.books, "v-1")).toEqual({
      id: "v-1", name: "Ada Quist", bankLast4: "", bankChanges: [], termsDays: 14, email: "ada@quist.example", phone: "+1 (503) 555-0142", address: "1 Mill Lane\nSalem, OR",
    });
  });

  it("are not added twice under a name that a bill would find", () => {
    for (const name of ["LOOM HOSTING", "Loom Hosting, Inc.", "alder & moss"]) expect(run({ type: "add_vendor", vendor: { id: "v-1", name } })).toMatchObject({ error: { code: "invalid_input" } });
    // Two companies, though nearly the same name.
    expect(run({ type: "add_vendor", vendor: { id: "v-1", name: "Alder & Moss Inc" } }).ok).toBe(true);
  });

  it("are found by name as the server finds them", () => {
    const named = (...names: string[]) => names.map((name) => ({ name }));
    expect(findCompany(named("Acme Inc", "Acme LLC"), "Acme")).toBeUndefined();
    expect(findCompany(named("Acme Inc", "Acme LLC"), "acme, llc")?.name).toBe("Acme LLC");
    expect(findCompany(named("Acme"), "Acme Corp.")?.name).toBe("Acme");
  });

  it("lose what is left out, and keep their name and what else is known", () => {
    const changed = run({ type: "change_vendor", vendorId: "harbor", email: "new@harborpoint.example" });
    if (!changed.ok) throw new Error(changed.error.message);
    const { termsDays, phone, address, email, name, taxNumberLast4, bankLast4 } = vendorIn(changed.value.books, "harbor");
    expect({ termsDays, phone, address, email, name, taxNumberLast4, bankLast4 }).toEqual({ email: "new@harborpoint.example", name: "Harbor Point Properties", taxNumberLast4: "4417", bankLast4: "2207" });
  });

  it.each([{ termsDays: 366 }, { termsDays: 1.5 }, { email: "nobody" }, { phone: "call me" }, { phone: "5".repeat(41) }, { address: "1\n2\n3\n4\n5\n6\n7" }])("refuse %j", (wrong) => {
    expect(run({ type: "change_vendor", vendorId: "harbor", ...wrong })).toMatchObject({ error: { code: "invalid_input" } });
  });

  it("lose their tax number with their form", () => {
    const kept = run({ type: "change_vendor_tax", vendorId: "harbor", form: "SERVICES", legalName: " Ada  Quist " });
    if (!kept.ok) throw new Error(kept.error.message);
    expect(vendorIn(kept.value.books, "harbor")).toMatchObject({ taxForm: "SERVICES", legalName: "Ada Quist", taxNumberLast4: "4417" });
    for (const form of [{ form: "NONE" as const }, {}]) {
      const dropped = run({ type: "change_vendor_tax", vendorId: "harbor", ...form });
      if (!dropped.ok) throw new Error(dropped.error.message);
      expect(vendorIn(dropped.value.books, "harbor")).not.toHaveProperty("taxNumberLast4");
      expect(vendorIn(dropped.value.books, "harbor")).not.toHaveProperty("taxNumberKind");
    }
  });
});
