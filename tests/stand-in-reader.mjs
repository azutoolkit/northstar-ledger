// Stands in for the Claude API: the "PDF" a test adds holds the answer, after its first line.
// Start the server and the worker with ANTHROPIC_BASE_URL=http://127.0.0.1:4180 and any ANTHROPIC_API_KEY.
import { createServer } from "node:http";

createServer(async (request, response) => {
  const chunks = [];
  for await (const chunk of request) chunks.push(chunk);
  const { messages } = JSON.parse(Buffer.concat(chunks).toString());
  const file = Buffer.from(messages[0].content[0].source.data, "base64").toString();
  // Long enough to see that it is being read.
  await new Promise((resolve) => setTimeout(resolve, 700));
  response.setHeader("Content-Type", "application/json");
  response.end(
    JSON.stringify({ type: "message", role: "assistant", stop_reason: "end_turn", usage: { input_tokens: 1, output_tokens: 1 }, content: [{ type: "text", text: file.slice(file.indexOf("\n") + 1) }] }),
  );
}).listen(4180, "127.0.0.1");
