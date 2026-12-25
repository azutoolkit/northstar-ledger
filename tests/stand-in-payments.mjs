// Stands in for Square, PayPal, Plaid and Mercury, with the pages a person would see there.
// Start the server and the worker with SQUARE_URL, PAYPAL_URL, PLAID_URL and MERCURY_URL set to http://127.0.0.1:4181,
// SQUARE_APP_ID=sq0idp-test, and anything as SQUARE_APP_SECRET, PLAID_CLIENT_ID and PLAID_SECRET. Every browser is a seller of
// its own at Square. A PayPal secret is good when it is "good", and a token of Mercury when it begins with "good".
// For payments through Plaid, make a company with `northstar company:create` first, and give its number to both as PLAID_TRANSFER_COMPANY.
// The test of it needs the email of its owner as PLAID_OFFICE. It runs once for each start of all this.
import { randomUUID } from "node:crypto";
import { createServer } from "node:http";

const HOME = process.env.NORTHSTAR_URL ?? "http://localhost:4173";
const PLACES = [
  ["L-1", "Water Street"],
  ["L-2", "Harbor Market"],
];

/** What each token opens. */
const accounts = new Map();
const sellers = new Map();
const newAccount = (seller = randomUUID()) => {
  const token = `token-${randomUUID()}`;
  if (!sellers.has(seller)) sellers.set(seller, { id: `M-${seller.slice(0, 8)}`, orders: [] });
  accounts.set(token, sellers.get(seller));
  return token;
};

/** Pages to pay on by their order, with what was paid there. */
const orders = new Map();
const usd = (amount) => ({ amount, currency: "USD" });

/** The payment, a part of it that was given back, and a sale in the shop, all in one payout. */
function payoutOf({ id, amount, refund }) {
  const at = new Date().toISOString();
  const entry = (type, gross, fee, details = {}) => ({
    id: `${type}-${id}`, type, effective_at: at, gross_amount_money: usd(gross), fee_amount_money: usd(fee), net_amount_money: usd(gross - fee), [`type_${type.toLowerCase()}_details`]: details,
  });
  const payment = { payment_id: `pay-${id}` };
  const entries = [entry("CHARGE", amount, 84, payment), entry("REFUND", -refund, 0, { ...payment, refund_id: `refund-${id}` }), { ...entry("CHARGE", 4000, 130, { payment_id: `shop-${id}` }), id: `shop-${id}` }];
  return { entries, payout: { id: `payout-${id}`, status: "SENT", created_at: at, amount_money: usd(entries.reduce((sum, { net_amount_money: { amount: net } }) => sum + net, 0)) } };
}

const agreedOrder = ({ id, isAgreed, capture }) => ({
  id, status: capture ? "COMPLETED" : isAgreed ? "APPROVED" : "PAYER_ACTION_REQUIRED", purchase_units: [capture ? { payments: { captures: [capture] } } : {}],
});

/** Banks by the token or the access that opens them, and visits to Plaid's page. A bank sells beans, and pays for some. */
const banks = new Map();
const visits = new Map();
const day = (ago) => new Date(Date.now() - ago * 86_400_000).toISOString().slice(0, 10);
const newBank = (key) => {
  banks.set(key, { lines: [{ id: `in-${key}`, on: day(2), amount: 18.5, text: "ACH CREDIT HARBOR INN" }, { id: `out-${key}`, on: day(1), amount: -6, text: "ACH DEBIT OAKLINE" }], removed: [] });
  return banks.get(key);
};
const holds = ({ lines }) => lines.reduce((sum, { amount }) => sum + amount, 100);
const plaidAccounts = (bank) => [["chk", "Checking", "0000"], ["sav", "Savings", "1111"]].map(([account_id, name, mask]) => ({
  account_id, name, mask, type: "depository", subtype: name.toLowerCase(), balances: { current: holds(bank), iso_currency_code: "USD" },
}));
const plaidLine = ({ id, on, amount, text }) => ({
  transaction_id: id, account_id: "chk", amount: -amount, date: on, pending: false, name: text, original_description: text, merchant_name: null, iso_currency_code: "USD",
});
const mercuryBank = ({ headers }) => {
  const token = (headers.authorization ?? "").split(" ")[1] ?? "";
  return token.startsWith("good") ? (banks.get(token) ?? newBank(token)) : undefined;
};
const mercury = (answer) => (asked) => {
  const bank = mercuryBank(asked);
  return bank ? { json: answer(bank) } : refuse(401, "unauthorized");
};
const plaid = (answer) => ({ body }) => {
  const asked = JSON.parse(body);
  const bank = banks.get(asked.access_token);
  return bank ? { json: answer(bank, asked) } : { status: 400, json: { error_type: "INVALID_INPUT", error_code: "INVALID_ACCESS_TOKEN" } };
};

const BANKS = {
  "POST /link/token/create": ({ body }) => {
    const { hosted_link: { completion_redirect_uri: back } } = JSON.parse(body);
    const link_token = `link-${randomUUID()}`;
    visits.set(link_token, { back });
    return { json: { link_token, hosted_link_url: `http://127.0.0.1:4181/bank?visit=${link_token}` } };
  },
  "GET /bank": ({ query }) => {
    const visit = query.get("visit");
    return { html: page("Sign in at your bank", `<p><a href="/bank/done?visit=${visit}&amp;in=1">Sign in</a> <a href="/bank/done?visit=${visit}">Leave</a></p>`) };
  },
  "GET /bank/done": ({ query }) => {
    const visit = visits.get(query.get("visit"));
    if (query.get("in")) visit.token = `public-${randomUUID()}`;
    return { status: 302, html: page("Going back", ""), headers: { Location: visit.back } };
  },
  "POST /link/token/get": ({ body }) => {
    const { token } = visits.get(JSON.parse(body).link_token);
    return { json: { link_sessions: [{ results: { item_add_results: token ? [{ public_token: token }] : [] } }] } };
  },
  "POST /item/public_token/exchange": () => {
    const access_token = `access-${randomUUID()}`;
    newBank(access_token);
    return { json: { access_token, item_id: `item-${access_token}` } };
  },
  "POST /accounts/get": plaid((bank, { access_token }) => ({ accounts: plaidAccounts(bank), item: { item_id: `item-${access_token}`, institution_name: "First Platypus Bank" } })),
  "POST /transactions/sync": plaid((bank, { cursor }) => ({
    added: cursor ? [] : bank.lines.map(plaidLine), modified: [], removed: [], next_cursor: "read", has_more: false, transactions_update_status: "HISTORICAL_UPDATE_COMPLETE", accounts: plaidAccounts(bank),
  })),
  "POST /item/remove": plaid(() => ({})),
  "GET /api/v1/organization": mercury(() => ({ organization: { id: `org-${randomUUID()}`, legalBusinessName: "Marsh Coffee LLC" } })),
  "GET /api/v1/accounts": mercury((bank) => ({
    accounts: [{ id: "acc-1", name: "Mercury Checking", kind: "checking", type: "mercury", status: "active", accountNumber: "0001112223", currentBalance: holds(bank) }], page: {},
  })),
  "GET /api/v1/account/acc-1/transactions": mercury(({ lines, removed }) => {
    const transactions = lines.map(({ id, on, amount, text }) => ({
      id, amount, status: removed.includes(id) ? "failed" : "sent", createdAt: `${on}T10:00:00Z`, postedAt: `${on}T15:00:00Z`, bankDescription: text, counterpartyName: "",
    }));
    return { transactions, total: transactions.length };
  }),
  // Not a page of Mercury. A test opens it when the bank takes back what came in.
  "GET /take-back": ({ query }) => {
    const bank = banks.get(query.get("token"));
    bank.removed.push(bank.lines[0].id);
    return { html: page("Taken back", "") };
  },
};

/** The part of Plaid that pays. It holds 500.00 at first, and what is moved there stays on its way. */
const paying = { available: 500_00, events: [], permissions: new Map(), transfers: [], sweeps: [] };
const dollars = (cents) => (cents / 100).toFixed(2);
const centsOf = (amount) => Math.round(Number(amount) * 100);
const once = (list, key, make) => list.find((one) => one.key === key) ?? list[list.push({ key, ...make() }) - 1];
const happened = (event_type, ids) => paying.events.push({ event_id: paying.events.length + 1, event_type, transfer_id: "", sweep_id: null, failure_reason: null, ...ids });
const transfer = (answer) => ({ body }) => ({ json: answer(JSON.parse(body)) });
const pageOf = (all, { offset, count }) => all.slice(offset, offset + count);

const TRANSFERS = {
  "POST /transfer/migrate_account": transfer(({ account_number }) => ({ access_token: `vendor-${account_number}`, account_id: "vendor" })),
  "POST /transfer/authorization/create": transfer(({ amount, idempotency_key: key }) => {
    if (centsOf(amount) > paying.available) return { authorization: { id: "none", decision: "declined", decision_rationale: { code: "NSF" } } };
    if (!paying.permissions.has(key)) paying.permissions.set(key, `auth-${randomUUID()}`);
    return { authorization: { id: paying.permissions.get(key), decision: "approved", decision_rationale: null } };
  }),
  "POST /transfer/create": transfer(({ amount, authorization_id }) => ({
    transfer: once(paying.transfers, authorization_id, () => {
      const id = `transfer-${randomUUID()}`;
      paying.available -= centsOf(amount);
      happened("pending", { transfer_id: id });
      return { id, authorization_id };
    }),
  })),
  "POST /transfer/list": transfer((asked) => ({ transfers: pageOf(paying.transfers, asked) })),
  "POST /transfer/ledger/get": transfer(() => ({ balance: { available: dollars(paying.available), pending: "0.00" } })),
  "POST /transfer/ledger/deposit": transfer(({ amount, description, idempotency_key }) => ({
    sweep: once(paying.sweeps, idempotency_key, () => {
      const id = randomUUID();
      happened("sweep.pending", { sweep_id: id });
      return { id, description, amount: `-${amount}`, created: new Date().toISOString(), status: "pending" };
    }),
  })),
  "POST /transfer/sweep/get": transfer(({ sweep_id }) => ({ sweep: paying.sweeps.find(({ id }) => id === sweep_id) })),
  "POST /transfer/sweep/list": transfer((asked) => ({ sweeps: pageOf(paying.sweeps, asked) })),
  "POST /transfer/event/sync": transfer(({ after_id }) => ({ transfer_events: paying.events.filter(({ event_id }) => event_id > after_id), has_more: false })),
};

const page = (title, body) => `<!doctype html><html lang="en"><title>${title}</title><main><h1>${title}</h1>${body}</main></html>`;
const refuse = (status, code) => ({ status, json: { errors: [{ code }] } });

const PUBLIC = {
  "GET /oauth2/authorize": ({ query, headers }) => {
    const seller = /seller=([\w-]+)/.exec(headers.cookie ?? "")?.[1] ?? randomUUID();
    const back = (answer) => `${HOME}/connect?${new URLSearchParams({ ...answer, state: query.get("state") ?? "" })}`.replaceAll("&", "&amp;");
    return { headers: { "Set-Cookie": `seller=${seller}; Path=/; HttpOnly` }, html: page("Allow access?", `<p><a href="${back({ code: seller, response_type: "code" })}">Allow</a> <a href="${back({ error: "access_denied" })}">Deny</a></p>`) };
  },
  "POST /oauth2/token": ({ body }) => ({ json: { access_token: newAccount(JSON.parse(body).code), refresh_token: "renewal", merchant_id: "M", expires_at: "2030-01-01T00:00:00Z" } }),
  "GET /pay": ({ query }) => {
    const order = orders.get(query.get("order"));
    if (!order || order.isClosed || order.payment) return { status: 410, html: page("This page is closed", "") };
    return { html: page(order.name, `<p>$${(order.amount / 100).toFixed(2)}</p><p><a href="/paid?order=${order.id}">Pay</a> <a href="${order.back.split("?")[0]}">Go back</a></p>`) };
  },
  "GET /paid": ({ query }) => {
    const order = orders.get(query.get("order"));
    if (order.isPayPal) {
      order.isAgreed = true;
      return { status: 302, html: page("Agreed", ""), headers: { Location: order.back } };
    }
    order.payment = { id: `pay-${order.id}`, status: "COMPLETED", total_money: usd(order.amount), created_at: new Date().toISOString() };
    return { status: 302, html: page("Paid", ""), headers: { Location: order.back } };
  },
  // Not a page of Square. A test opens it when the seller gave something back and is paid out.
  "GET /give-back": ({ query }) => {
    for (const order of sellers.get(query.get("seller")).orders) order.refund = 850;
    return { html: page("Given back", "") };
  },
  "POST /oauth2/revoke": () => ({ json: { success: true } }),
  "POST /v1/oauth2/token": ({ headers }) =>
    Buffer.from((headers.authorization ?? "").split(" ")[1] ?? "", "base64").toString().endsWith(":good")
      ? { json: { access_token: newAccount(), expires_in: 32400, scope: "https://uri.paypal.com/services/reporting/search/read" } }
      : refuse(401, "invalid_client"),
};

const SIGNED_IN = {
  "GET /v2/merchants/me": ({ account }) => ({ json: { merchant: { id: account.id, business_name: "Marsh Coffee", status: "ACTIVE" } } }),
  "GET /v2/locations": () => ({
    json: { locations: PLACES.map(([id, name]) => ({ id, name, currency: "USD", status: "ACTIVE", capabilities: ["CREDIT_CARD_PROCESSING"] })) },
  }),
  "POST /v2/online-checkout/payment-links": ({ body, account }) => {
    const { idempotency_key: id, quick_pay: { name, price_money: { amount } }, checkout_options: { redirect_url: back } } = JSON.parse(body);
    if (!orders.has(id)) {
      orders.set(id, { id, name, amount, back });
      account.orders.push(orders.get(id));
    }
    return { json: { payment_link: { id, order_id: id, url: `http://127.0.0.1:4181/pay?order=${id}` } } };
  },
  "GET /v2/orders/:id": ({ id }) => {
    const { payment, isClosed } = orders.get(id);
    return { json: { order: { id, state: isClosed ? "CANCELED" : "OPEN", ...(payment && { tenders: [{ id: payment.id, type: "CARD" }] }) } } };
  },
  "GET /v2/payments/:id": ({ id }) => ({ json: { payment: orders.get(id.slice("pay-".length)).payment } }),
  "DELETE /v2/online-checkout/payment-links/:id": ({ id }) => {
    orders.get(id).isClosed = true;
    return { json: { id, cancelled_order_id: id } };
  },
  "POST /v2/checkout/orders": ({ body, headers }) => {
    const { purchase_units: [{ description: name, amount: { value } }], payment_source: { paypal: { experience_context: { return_url: back } } } } = JSON.parse(body);
    const id = headers["paypal-request-id"];
    if (!orders.has(id)) orders.set(id, { id, name, amount: Math.round(Number(value) * 100), back, isPayPal: true });
    return { json: { id, status: "PAYER_ACTION_REQUIRED", links: [{ rel: "payer-action", href: `http://127.0.0.1:4181/pay?order=${id}` }] } };
  },
  "GET /v2/checkout/orders/:id": ({ id }) => ({ json: agreedOrder(orders.get(id)) }),
  "POST /v2/checkout/orders/:id/capture": ({ id }) => {
    const order = orders.get(id);
    const money = (amount) => ({ currency_code: "USD", value: (amount / 100).toFixed(2) });
    order.capture ??= {
      id: `C${id}`, status: "COMPLETED", create_time: new Date().toISOString(), amount: money(order.amount), seller_receivable_breakdown: { paypal_fee: money(114) },
    };
    return { status: 201, json: agreedOrder(order) };
  },
  "GET /v2/refunds": ({ account }) => ({
    json: {
      refunds: account.orders.filter(({ refund }) => refund).map(({ id, refund }) => ({
        id: `refund-${id}`, payment_id: `pay-${id}`, status: "COMPLETED", amount_money: usd(refund), created_at: new Date().toISOString(),
      })),
    },
  }),
  "GET /v2/payouts": ({ account }) => ({ json: { payouts: account.orders.filter(({ refund }) => refund).map((order) => payoutOf(order).payout) } }),
  "GET /v2/payouts/:id/payout-entries": ({ id }) => ({ json: { payout_entries: payoutOf(orders.get(id.slice("payout-".length))).entries } }),
  "GET /v1/reporting/transactions": () => ({ json: { transaction_details: [], account_number: "PPMARSH", page: 1, total_items: 0, total_pages: 0 } }),
};

createServer(async (request, response) => {
  const chunks = [];
  for await (const chunk of request) chunks.push(chunk);
  const { pathname, searchParams: query } = new URL(request.url, HOME);
  const route = `${request.method} ${pathname}`;
  const asked = { query, headers: request.headers, body: Buffer.concat(chunks).toString() };
  const account = accounts.get((request.headers.authorization ?? "").split(" ")[1]);
  const signedIn = () => {
    const [, before, id, after = ""] = /^(.*\/)(?!capture$|payout-entries$)([^/]+?)(\/capture|\/payout-entries)?$/.exec(route) ?? [];
    const answers = SIGNED_IN[route] ?? SIGNED_IN[`${before}:id${after}`];
    // It starts empty, and the worker may still ask about something from before.
    const isForgotten = id && /^\S+ \/v2\/(checkout\/)?orders\//.test(route) && !orders.has(id);
    return (isForgotten ? undefined : answers?.({ ...asked, account, id })) ?? refuse(404, "NOT_FOUND");
  };
  const answer = (PUBLIC[route] ?? BANKS[route] ?? TRANSFERS[route])?.(asked) ?? (account ? signedIn() : refuse(401, "UNAUTHORIZED"));
  response.writeHead(answer.status ?? 200, { "Content-Type": answer.html ? "text/html" : "application/json", ...answer.headers });
  response.end(answer.html ?? JSON.stringify(answer.json ?? {}));
}).listen(4181, "127.0.0.1");
