// Stands in for QuickBooks, Xero and NetSuite, with the pages a person would see there.
// Start the server and the worker with QUICKBOOKS_URL, XERO_URL and NETSUITE_URL set to http://127.0.0.1:4182, and anything as
// QUICKBOOKS_APP_ID, QUICKBOOKS_APP_SECRET, XERO_APP_ID and XERO_APP_SECRET. Everybody who allows access has a company of their own.
import { randomUUID } from "node:crypto";
import { createServer } from "node:http";

const HOME = process.env.NORTHSTAR_URL ?? "http://localhost:4173";

/** What each token opens: the accounts of a company, and what was booked there. */
const companies = new Map();
const open = (id, accounts) => {
  if (!companies.has(id)) companies.set(id, { id, accounts: accounts.map(([key, name, type, code]) => ({ id: key, name, type, code })), booked: [], isClosed: false });
  return companies.get(id);
};
const tokens = new Map();
const grant = (company) => {
  const token = ["{}", JSON.stringify({ xero_userid: company.id, n: randomUUID() }), "signature"].map((part) => Buffer.from(part).toString("base64url")).join(".");
  tokens.set(token, company);
  return { json: { access_token: token, refresh_token: `renewal-${company.id}`, expires_in: 3600, token_type: "bearer" } };
};
const page = (title, body) => ({ html: `<!doctype html><html lang="en"><title>${title}</title><main><h1>${title}</h1>${body}</main></html>` });
const allow = (query, answer) => {
  const back = (more) => `${HOME}/connect?${new URLSearchParams({ ...more, state: query.get("state") ?? "" })}`.replaceAll("&", "&amp;");
  return page("Allow access?", `<p><a href="${back(answer)}">Allow</a> <a href="${back({ error: "access_denied" })}">Deny</a></p>`);
};

const INTUIT = [["35", "Checking", "Bank"], ["84", "Accounts Receivable (A/R)", "Accounts Receivable"], ["79", "Sales", "Income"], ["8", "Rent or Lease", "Expense"]];
const CLASSES = { Bank: "Asset", "Accounts Receivable": "Asset", "Other Current Asset": "Asset", "Fixed Asset": "Asset", "Accounts Payable": "Liability", "Credit Card": "Liability", "Other Current Liability": "Liability", "Long Term Liability": "Liability", Equity: "Equity", Income: "Revenue", Expense: "Expense" };
const XERO = [["x-090", "Business Checking", "BANK", "090"], ["x-200", "Sales", "REVENUE", "200"], ["x-469", "Rent", "OVERHEADS", "469"]];
const XERO_CLASSES = { BANK: "ASSET", CURRENT: "ASSET", FIXED: "ASSET", CURRLIAB: "LIABILITY", TERMLIAB: "LIABILITY", EQUITY: "EQUITY", REVENUE: "REVENUE", OVERHEADS: "EXPENSE", EXPENSE: "EXPENSE" };
const SUITE = [
  "Bank:Cash", "OthCurrAsset:Accounts Receivable", "OthCurrAsset:Allowance for Bad Debt", "OthCurrAsset:AR Clearing", "OthCurrAsset:Inventory", "OthCurrAsset:Prepaid Expenses", "FixedAsset:Equipment",
  "FixedAsset:Accumulated Depreciation", "OthCurrLiab:Accounts Payable", "OthCurrLiab:AP Clearing", "OthCurrLiab:Credit Cards", "OthCurrLiab:Sales Tax Payable", "OthCurrLiab:Payroll Liabilities", "LongTermLiab:Loans",
  "Equity:Owner's Equity", "Equity:Retained Earnings", "Income:Sales Revenue", "Income:Sales Returns", "Expense:Software", "Expense:Rent", "Expense:Merchant Fees", "Expense:Professional Services",
  "Expense:Office & Packaging", "Expense:Utilities", "Expense:Marketing", "Expense:Repairs & Maintenance", "Expense:Freight", "Expense:Bank Fees", "OthCurrAsset:Money at Plaid", "OthCurrLiab:Customer Deposits",
].map((text, index) => [String(index + 1), text.split(":")[1], text.split(":")[0], String(1000 + index)]);

const intuitAccount = ({ id, name, type }) => ({ Id: id, Name: name, FullyQualifiedName: name, AccountType: type, Classification: CLASSES[type], Active: true, CurrencyRef: { value: "USD" } });
const xeroAccount = ({ id, name, type, code }) => ({ AccountID: id, Name: name, Type: type, Code: code, Class: XERO_CLASSES[type], Status: "ACTIVE" });
const add = (company, name, type, code) => company.accounts[company.accounts.push({ id: `new-${company.accounts.length}`, name, type, code }) - 1];
const book = (company, mark) => company.booked[company.booked.push({ id: String(1000 + company.booked.length), mark }) - 1];

/** A code or a renewal names its company. */
const company = (body, accounts) => {
  const form = new URLSearchParams(body);
  return open((form.get("code") ?? form.get("refresh_token") ?? "").replace("renewal-", ""), accounts);
};

const PUBLIC = {
  "GET /connect/oauth2": ({ query }) => {
    const id = String(Date.now());
    return allow(query, { code: id, realmId: id });
  },
  "GET /identity/connect/authorize": ({ query }) => allow(query, { code: randomUUID() }),
  "POST /oauth2/v1/tokens/bearer": ({ body }) => grant(company(body, INTUIT)),
  "POST /connect/token": ({ body }) => grant(company(body, XERO)),
  "POST /v2/oauth2/tokens/revoke": () => ({ json: {} }),
  "POST /connect/revocation": () => ({ json: {} }),
  // NetSuite tells companies apart by who asks.
  "POST /services/rest/auth/oauth2/v1/token": ({ body }) => {
    const { iss } = JSON.parse(Buffer.from(new URLSearchParams(body).get("client_assertion").split(".")[1], "base64url").toString());
    return iss.startsWith("good") ? grant(open(iss, SUITE)) : { status: 400, json: { error: "invalid_client" } };
  },
  // Not a page of any of them. A test opens it when a month is closed there, or open again.
  "GET /close": ({ query }) => {
    for (const each of companies.values()) if (each.id === query.get("company")) each.isClosed = query.get("closed") === "yes";
    return page("Changed", "");
  },
};

const intuitFault = (Detail) => ({ status: 400, json: { Fault: { Error: [{ Message: "Account period closed", Detail, code: "6200" }], type: "ValidationFault" } } });

function quickbooks({ route, query, body, books }) {
  if (route.includes("/companyinfo/")) return { json: { CompanyInfo: { CompanyName: "Marsh Coffee LLC" } } };
  if (route.endsWith("/query")) {
    const text = query.get("query");
    const mark = /DocNumber = '([^']+)'/.exec(text)?.[1];
    if (text.includes("from Preferences")) return { json: { QueryResponse: { Preferences: [{ CurrencyPrefs: { HomeCurrency: { value: "USD" } } }] } } };
    if (mark) return { json: { QueryResponse: { JournalEntry: books.booked.filter((one) => one.mark === mark).map(({ id, note }) => ({ Id: id, DocNumber: mark, PrivateNote: note })) } } };
    return { json: { QueryResponse: { Account: books.accounts.map(intuitAccount) } } };
  }
  const sent = JSON.parse(body);
  if (route.endsWith("/account")) return { json: { Account: intuitAccount(add(books, sent.Name, sent.AccountType)) } };
  if (books.isClosed) return intuitFault("The account period has closed and the account books cannot be updated through the QuickBooks Online Services API.");
  const entry = book(books, sent.DocNumber);
  entry.note = sent.PrivateNote;
  return { json: { JournalEntry: { Id: entry.id } } };
}

function xero({ route, query, body, headers, books }) {
  if (route === "GET /connections") return { json: ["Marsh Coffee", "Marsh Bakery"].map((tenantName, index) => ({ id: `c-${index}`, tenantId: `t-${index}`, tenantType: "ORGANISATION", tenantName })) };
  if (!headers["xero-tenant-id"]) return { status: 403, json: {} };
  if (route.endsWith("/Organisation")) return { json: { Organisations: [{ Name: "Marsh", BaseCurrency: "USD" }] } };
  if (route.startsWith("GET") && route.endsWith("/Accounts")) return { json: { Accounts: books.accounts.map(xeroAccount) } };
  if (route.startsWith("GET")) {
    const mark = /"([^"]+)"/.exec(query.get("where"))?.[1];
    return { json: { ManualJournals: books.booked.filter((one) => one.mark === mark).map(({ id }) => ({ ManualJournalID: id, Narration: mark })) } };
  }
  const sent = JSON.parse(body);
  if (route.endsWith("/Accounts")) return { json: { Accounts: [xeroAccount(add(books, sent.Name, sent.Type, sent.Code))] } };
  return { json: { ManualJournals: [{ ManualJournalID: book(books, sent.Narration).id }] } };
}

function netsuite({ route, body, books }) {
  if (route.endsWith("/suiteql")) {
    const { q } = JSON.parse(body);
    const items = q.includes("FROM subsidiary") ? undefined : q.includes("FROM currency") ? [{ symbol: "USD" }] : books.accounts.map(({ id, name, type, code }) => ({ id, fullname: name, accttype: type, acctnumber: code, issummary: "F" }));
    return items ? { json: { items, hasMore: false } } : { status: 400, json: { "o:errorDetails": [{ detail: "Record 'subsidiary' was not found." }] } };
  }
  if (route.startsWith("GET")) {
    const found = books.booked.find(({ mark }) => route.endsWith(`eid:${mark}`));
    return found ? { json: { id: found.id } } : { status: 404, json: {} };
  }
  return { status: 204, headers: { Location: `/services/rest/record/v1/journalEntry/${book(books, JSON.parse(body).externalId).id}` } };
}

createServer(async (request, response) => {
  const chunks = [];
  for await (const chunk of request) chunks.push(chunk);
  const { pathname, searchParams: query } = new URL(request.url, HOME);
  const route = `${request.method} ${pathname}`;
  const books = tokens.get((request.headers.authorization ?? "").split(" ")[1]);
  const asked = { route, query, headers: request.headers, body: Buffer.concat(chunks).toString(), books };
  const service = pathname.startsWith("/v3/company/") ? quickbooks : pathname.startsWith("/services/rest/") ? netsuite : xero;
  const answer = PUBLIC[route]?.(asked) ?? (books ? service(asked) : { status: 401, json: {} });
  response.writeHead(answer.status ?? 200, { "Content-Type": answer.html ? "text/html" : "application/json", ...answer.headers });
  response.end(answer.status === 204 ? undefined : (answer.html ?? JSON.stringify(answer.json ?? {})));
}).listen(4182, "127.0.0.1");
