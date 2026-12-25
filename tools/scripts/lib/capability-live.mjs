import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { randomUUID } from "node:crypto";
import { createServer } from "node:http";
import { once } from "node:events";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";

export { cachedSmoke, smokeAdapter } from "./adapter-smoke.mjs";

export const localModelOrigin = "http://127.0.0.1:11434";
export const localModelId = "gemma4:e4b";

export function resolveLocalModelId(env = process.env) {
  const override = env?.LICOUP_LOCAL_LLM_MODEL?.trim();
  return override || localModelId;
}

export function resolveLocalModelOrigin(env = process.env) {
  const raw = env.LICOUP_LOCAL_LLM_URL || env.LICOUP_LOCAL_LLM_ORIGIN || localModelOrigin;
  return parseLoopbackOrigin(raw);
}

function parseLoopbackOrigin(raw) {
  // URL parsing alone normalizes alternate IPv4 forms and erases dot segments.
  const allowed = /^https?:\/\/(?:127\.0\.0\.1|\[::1\]|localhost)(?::\d+)?\/?$/i;
  const parsed = typeof raw === "string" && allowed.test(raw) && URL.parse(raw);
  if (!parsed) {
    throw Error("Local model origin must target loopback only (HTTP(S), optional port, no credentials, path, query or fragment)");
  }
  if (parsed.hostname === "localhost") parsed.hostname = "127.0.0.1";
  return parsed.origin;
}

export function modelMatches(entryName, expected) {
  if (typeof entryName !== "string" || !entryName) return false;
  if (entryName === expected) return true;
  if (!expected.includes(":") && entryName === `${expected}:latest`) return true;
  return false;
}

export async function assertLocalModelReady({
  origin = resolveLocalModelOrigin(),
  model = resolveLocalModelId(),
  timeoutMs = 5000,
} = {}) {
  const base = parseLoopbackOrigin(origin);
  let versionResponse;
  try {
    versionResponse = await fetch(`${base}/api/version`, {
      redirect: "error",
      signal: AbortSignal.timeout(timeoutMs),
    });
  } catch (error) {
    throw Error(
      `Loopback Ollama is not reachable at ${base}; start Ollama with ${model} installed before running --live-local-llm (${error.cause?.code ?? error.message})`,
    );
  }
  const versionBody = versionResponse.ok ? await versionResponse.json().catch(() => null) : null;
  assert.ok(versionBody && typeof versionBody.version === "string" && versionBody.version.length > 0,
    `Invalid loopback Ollama /api/version response at ${base}`);

  const tagsResponse = await fetch(`${base}/api/tags`, {
    redirect: "error",
    signal: AbortSignal.timeout(timeoutMs),
  });
  assert.ok(tagsResponse.ok, `Loopback Ollama /api/tags failed with HTTP ${tagsResponse.status} at ${base}`);
  const tagsBody = await tagsResponse.json().catch(() => null);
  const models = Array.isArray(tagsBody?.models) ? tagsBody.models : [];
  assert.ok(
    models.some(entry => modelMatches(entry?.name, model) || modelMatches(entry?.model, model)),
    `Loopback Ollama at ${base} does not have model ${model} installed`,
  );
  return { origin: base, model, version: versionBody.version };
}

export async function liveTurn(binary, dataHome, options, environment) {
  const { origin, model } = await assertLocalModelReady(options);
  const env = { ...environment, LICOUP_CLI_BIN: binary };
  const receipt = randomUUID();
  let answered = false;
  // The built-in runtime speaks OpenAI; use a private loopback port rather
  // than reconfiguring the user's gateway. Ollama owns the actual reply.
  const gateway = createServer(async (request, response) => {
    try {
      assert.equal(request.method, "POST");
      assert.equal(request.url, "/v1/chat/completions");
      const chunks = [];
      let size = 0;
      for await (const chunk of request) {
        size += chunk.length;
        assert.ok(size <= 1024 * 1024);
        chunks.push(chunk);
      }
      const body = JSON.parse(Buffer.concat(chunks));
      assert.equal(body.model, model);
      assert.ok(body.messages.some(m => m.role === "user" && m.content.includes(receipt)));
      const upstream = await fetch(`${origin}/api/chat`, {
        method: "POST",
        redirect: "error",
        signal: AbortSignal.timeout(180_000),
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ model, messages: body.messages, tools: body.tools, stream: false, think: false,
          options: { temperature: 0 } }),
      });
      assert.ok(upstream.ok, `Ollama HTTP ${upstream.status}`);
      const result = await upstream.json();
      assert.ok(result.done && modelMatches(result.model, model) && result.message.role === "assistant");
      answered = result.message.content.includes(receipt);
      const message = { ...result.message };
      if (message.tool_calls) message.tool_calls = message.tool_calls.map(call => ({ ...call, type: "function",
        function: { ...call.function, arguments: JSON.stringify(call.function.arguments) } }));
      const data = JSON.stringify({ model, choices: [{ index: 0, finish_reason: message.tool_calls?.length ? "tool_calls" : "stop", message }] });
      response.writeHead(200, { "content-type": "application/json", "content-length": Buffer.byteLength(data) }).end(data);
    } catch (error) {
      response.writeHead(502).end(JSON.stringify({ error: error.message }));
    }
  });
  gateway.listen(0, "127.0.0.1");
  await once(gateway, "listening");
  try {
    await promisify(execFile)("flutter", ["test", `--dart-define=LICOUP_TEST_DATA_HOME=${dataHome}`, "--no-pub", "--reporter", "expanded",
      "test/native_json_rpc_cli_contract_test.dart", "--plain-name", "built-in Agent echoes a live model receipt"], {
      cwd: fileURLToPath(new URL("../../../apps/desktop/", import.meta.url)),
      timeout: 210_000,
      maxBuffer: 16 * 1024 * 1024,
      env: {
        ...env,
        LICOUP_VERIFY_RECEIPT: receipt,
        LICOUP_VERIFY_MODEL: model,
        LICOUP_VERIFY_GATEWAY_PORT: String(gateway.address().port),
      },
    }).catch(error => { throw Error(error.stdout || error.message); });
    assert.ok(answered, "No matching live model response");
    return { agent: "lico-agent", model, receipt };
  } finally {
    gateway.closeAllConnections?.();
    await new Promise(resolve => gateway.close(resolve));
  }
}
