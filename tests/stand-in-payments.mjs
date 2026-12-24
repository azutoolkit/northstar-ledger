// Stands in for Square and PayPal, with the pages a person would see there.
// Start the server and the worker with SQUARE_URL and PAYPAL_URL set to http://127.0.0.1:4181, SQUARE_APP_ID=sq0idp-test and
// any SQUARE_APP_SECRET. Every code makes an account of its own. A PayPal secret is good when it is "good".
import { randomUUID } from "node:crypto";
import { createServer } from "node:http";

const HOME = process.env.NORTHSTAR_URL ?? "http://localhost:4173";
const PLACES = [
  ["L-1", "Water Street"],
  ["L-2", "Harbor Market"],
];

/** What each token opens. */
const accounts = new Map();
const newAccount = () => {
  const token = `token-${randomUUID()}`;
  accounts.set(token, { id: `M-${randomUUID().slice(0, 8)}` });
  return token;
};

/** Pages to pay on by their order, with what was paid there. */
const orders = new Map();
const usd = (amount) => ({ amount, currency: "USD" });

const agreedOrder = ({ id, isAgreed, capture }) => ({
  id, status: capture ? "COMPLETED" : isAgreed ? "APPROVED" : "PAYER_ACTION_REQUIRED", purchase_units: [capture ? { payments: { captures: [capture] } } : {}],
});

const page = (title, body) => `<!doctype html><html lang="en"><title>${title}</title><main><h1>${title}</h1>${body}</main></html>`;
const refuse = (status, code) => ({ status, json: { errors: [{ code }] } });

const PUBLIC = {
  "GET /oauth2/authorize": ({ query }) => {
    const back = (answer) => `${HOME}/connect?${new URLSearchParams({ ...answer, state: query.get("state") ?? "" })}`.replaceAll("&", "&amp;");
    return { html: page("Allow access?", `<p><a href="${back({ code: "allowed", response_type: "code" })}">Allow</a> <a href="${back({ error: "access_denied" })}">Deny</a></p>`) };
  },
  "POST /oauth2/token": () => ({ json: { access_token: newAccount(), refresh_token: "renewal", merchant_id: "M", expires_at: "2030-01-01T00:00:00Z" } }),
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
  "POST /v2/online-checkout/payment-links": ({ body }) => {
    const { idempotency_key: id, quick_pay: { name, price_money: { amount } }, checkout_options: { redirect_url: back } } = JSON.parse(body);
    if (!orders.has(id)) orders.set(id, { id, name, amount, back });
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
  "GET /v2/refunds": () => ({ json: {} }),
  "GET /v2/payouts": () => ({ json: {} }),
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
    const [, before, id, after = ""] = /^(.*\/)(?!capture$)([^/]+?)(\/capture)?$/.exec(route) ?? [];
    const answers = SIGNED_IN[route] ?? SIGNED_IN[`${before}:id${after}`];
    return answers?.({ ...asked, account, id }) ?? refuse(404, "NOT_FOUND");
  };
  const answer = PUBLIC[route]?.(asked) ?? (account ? signedIn() : refuse(401, "UNAUTHORIZED"));
  response.writeHead(answer.status ?? 200, { "Content-Type": answer.html ? "text/html" : "application/json", ...answer.headers });
  response.end(answer.html ?? JSON.stringify(answer.json ?? {}));
}).listen(4181, "127.0.0.1");
