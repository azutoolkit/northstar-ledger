// Stands in for Caddy in the browser tests: /v1 goes to the server, everything else to the interface, and the server
// hears the visitor's real address and not the one they claim.
import { createServer, request } from "node:http";

const [port, api, pages] = process.argv.slice(2);

createServer((incoming, outgoing) => {
  const target = new URL(incoming.url.startsWith("/v1/") ? api : pages);
  const headers = { ...incoming.headers, "x-forwarded-for": incoming.socket.remoteAddress, "x-forwarded-proto": "http", "x-forwarded-host": incoming.headers.host };
  const onward = request({ host: target.hostname, port: target.port, method: incoming.method, path: incoming.url, headers }, (answer) => {
    outgoing.writeHead(answer.statusCode, answer.rawHeaders);
    answer.pipe(outgoing);
  });
  onward.on("error", () => outgoing.destroy());
  outgoing.on("close", () => onward.destroy());
  incoming.pipe(onward);
}).listen(Number(port));
