// Stands in for Square and PayPal, with the pages a person would see there.
// Start the server and the worker with SQUARE_URL and PAYPAL_URL set to http://127.0.0.1:4181, SQUARE_APP_ID=sq0idp-test and
// any SQUARE_APP_SECRET. Every browser is a seller of its own at Square. A PayPal secret is good when it is "good".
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
  const answer = PUBLIC[route]?.(asked) ?? (account ? signedIn() : refuse(401, "UNAUTHORIZED"));
  response.writeHead(answer.status ?? 200, { "Content-Type": answer.html ? "text/html" : "application/json", ...answer.headers });
  response.end(answer.html ?? JSON.stringify(answer.json ?? {}));
}).listen(4181, "127.0.0.1");
