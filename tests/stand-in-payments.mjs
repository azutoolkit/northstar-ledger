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

const page = (title, body) => `<!doctype html><html lang="en"><title>${title}</title><main><h1>${title}</h1>${body}</main></html>`;
const refuse = (status, code) => ({ status, json: { errors: [{ code }] } });

const PUBLIC = {
  "GET /oauth2/authorize": ({ query }) => {
    const back = (answer) => `${HOME}/connect?${new URLSearchParams({ ...answer, state: query.get("state") ?? "" })}`.replaceAll("&", "&amp;");
    return { html: page("Allow access?", `<p><a href="${back({ code: "allowed", response_type: "code" })}">Allow</a> <a href="${back({ error: "access_denied" })}">Deny</a></p>`) };
  },
  "POST /oauth2/token": () => ({ json: { access_token: newAccount(), refresh_token: "renewal", merchant_id: "M", expires_at: "2030-01-01T00:00:00Z" } }),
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
  "GET /v1/reporting/transactions": () => ({ json: { transaction_details: [], account_number: "PPMARSH", page: 1, total_items: 0, total_pages: 0 } }),
};

createServer(async (request, response) => {
  const chunks = [];
  for await (const chunk of request) chunks.push(chunk);
  const { pathname, searchParams: query } = new URL(request.url, HOME);
  const route = `${request.method} ${pathname}`;
  const asked = { query, headers: request.headers, body: Buffer.concat(chunks).toString() };
  const account = accounts.get((request.headers.authorization ?? "").split(" ")[1]);
  const answer = PUBLIC[route]?.(asked) ?? (!account ? refuse(401, "UNAUTHORIZED") : (SIGNED_IN[route]?.({ ...asked, account }) ?? refuse(404, "NOT_FOUND")));
  response.writeHead(answer.status ?? 200, { "Content-Type": answer.html ? "text/html" : "application/json", ...answer.headers });
  response.end(answer.html ?? JSON.stringify(answer.json ?? {}));
}).listen(4181, "127.0.0.1");
