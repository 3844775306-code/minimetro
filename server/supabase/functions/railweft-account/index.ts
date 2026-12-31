// Web clients cannot install the native app's certificate. Verify that same public
// certificate here. URLs are fixed; user input never selects a host, path or header.
const certificate = `-----BEGIN CERTIFICATE-----
MIIEUTCCArmgAwIBAgIUEMOqnNah6oWmb8yzX/EL7f5DkwAwDQYJKoZIhvcNAQEL
BQAwHDEaMBgGA1UEAwwRcm9vbXMuY3IuaW50ZXJuYWwwHhcNMjYxMjI3MDcyNjMy
WhcNMjkwMzMxMDcyNjMyWjAcMRowGAYDVQQDDBFyb29tcy5jci5pbnRlcm5hbDCC
AaIwDQYJKoZIhvcNAQEBBQADggGPADCCAYoCggGBAKjM6W44J1y8M0VeHmyw/Acc
5899i6JSQY+vAvZwFVBQNDLxY5lqeNcisdNWtRnlrsiLp6wMPGzKLOJUteEPKotd
thxgX5Ct2kXSs1scgypWIM2CGjNlG4NNBp3cX2D2ZdljQ4XJNytCWKvExKumcXtL
cjgMfL4b7gMRGWa8r1FVNduGWNbGcKa0pEWC3IwQnEfAQucMowJ/4cnv7gmDqF2T
iFsjxCAwQQ5UfzT3VzZ5Gslu74kYQVz3Sk0ywHaKKxlau4qQuyZq5O4V0PQEgbuN
OrcPUC2nnGiyLJzeuQUbpFYo2EzyP/x3c/0x/sw6WTY4m38eTavDczHLtKnjISh3
sFbEuZdgzZOBc6FvHsX/sdKSMMznvCWSKoAMuyOCe3mIdYrw7m3mffbgkdkG5EJ7
KPe6YJsQ9/CsrTsa2JgKYQQXeuPZX2gDLBEoGMYmsaGMOnFVIRFvf0TdoQAj9j9E
2jjQ1GiAEZfi33FAyrTArj7YiUQWCnRUGaNbDU8fkQIDAQABo4GKMIGHMB0GA1Ud
DgQWBBSBQaottnepIjKcU0opFFryDS63MDAfBgNVHSMEGDAWgBSBQaottnepIjKc
U0opFFryDS63MDAiBgNVHREEGzAZghFyb29tcy5jci5pbnRlcm5hbIcEi+AofjAM
BgNVHRMBAf8EAjAAMBMGA1UdJQQMMAoGCCsGAQUFBwMBMA0GCSqGSIb3DQEBCwUA
A4IBgQBiKWt/0upC+TSMg2laP0AR+RZKR7MsdPBkXzrwKqy+iBQQ1CbCSjV0Xhle
Er3X/xqD9oIln0u/ARdLdDz4IkBL9ZxmXFHHHYiGWwtzGQB2joR9rLpdDvWhU1Hy
7tRX5buqgX4Od8M17c/E4fyHt+RLPQfcB/TMn9CTR8Yclpa7PBEyRID4Ew7OqXVL
lrkbYFMoDYNrmi5k4pngvd1VT/JJ58XXlXY5XlbXbvfMT3kJvrWy8sGBPK0JZUX9
Z5uzz+uUpzdep/SK+70Uf8twjTOlY8Af7byPHOQugEnOp//TpZJ+cgO6/+LaSz1I
zQZGw1Lr8wTN5FZ16HLCVuY5vBaievBik63XqozCbjn1XeZCVw4vQ7c2iPYIgCMz
/lM6zqPSSrdnbc1Rfwz2rx37iqlNH1wwn+zBL5WXgQUmBrWBgDTdBsrElrSxLs/l
WIPs0qE10qXB9Hj4hwLClRunDm5nbZrIGxyrxLyJTtExyKAD103/pIGlmdyaVk4D
zurwIYY=
-----END CERTIFICATE-----
`
const upstream = "https://139.224.40.126/railweft/v1/"
const site = "https://3844775306-code.github.io"
const local = /^http:\/\/(?:127\.0\.0\.1|localhost)(?::\d{1,5})?$/
const privateOps = ["me", "sync", "logout", "delete"]
const publicOps = ["send", "bind", "reset", "login"]
const maxBytes = 24 * 1024

// The RPC sees only one of three budget labels. Never pass it a URL, user identifier,
// address, email, password, OTP, session, or progress.
async function admit(op: string): Promise<boolean> {
  const url = Deno.env.get("SUPABASE_URL")!
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!
  const category_name = op === "send" ? "mail" : privateOps.includes(op) ? "profile" : "auth"
  const response = await fetch(url + "/rest/v1/rpc/railweft_web_admit", {
    method: "POST", redirect: "error", signal: AbortSignal.timeout(3500),
    headers: { apikey: key, Authorization: "Bearer " + key, "Content-Type": "application/json" },
    body: JSON.stringify({ category_name }),
  })
  if (!response.ok) throw new Error("budget unavailable")
  return (await response.json()) === true
}

async function readBody(req: Request) {
  const reader = req.body?.getReader()
  if (!reader) return null
  const bytes = new Uint8Array(maxBytes)
  let n = 0
  try {
    while (true) {
      const {value, done} = await reader.read()
      if (done) break
      if (n + value.byteLength > maxBytes) return null
      bytes.set(value, n)
      n += value.byteLength
    }
    return JSON.parse(new TextDecoder("utf-8", {fatal: true}).decode(bytes.subarray(0,n)))
  } catch { return null } finally { await reader.cancel().catch(() => {}) }
}

Deno.serve(async (req: Request) => {
  const origin = req.headers.get("Origin") || ""
  const allowed = origin === site || local.test(origin)
  const headers = new Headers({
    "Cache-Control": "no-store", "Content-Type": "application/json; charset=utf-8",
    "X-Content-Type-Options": "nosniff", "Vary": "Origin",
  })
  if (allowed) {
    headers.set("Access-Control-Allow-Origin", origin)
    headers.set("Access-Control-Allow-Methods", "POST, GET, OPTIONS")
    headers.set("Access-Control-Allow-Headers", "content-type, x-railweft-client")
    headers.set("Access-Control-Max-Age", "300")
  }
  const reject = (status: number, error: string) =>
    Response.json({ok:false, error}, {status, headers})
  if (origin && !allowed) return reject(403, "origin")
  if (req.method === "OPTIONS") return new Response(null, {status:204, headers})
  const status = req.method === "GET"
  const target = new URL(req.url)
  if (target.search || !target.pathname.endsWith("/railweft-account")) return reject(404,"input")
  let client: Deno.HttpClient | undefined
  try {
    let payload: string | undefined
    if (!status) {
      if (!allowed || req.headers.get("x-railweft-client") !== "1") return reject(403,"origin")
      if (req.method !== "POST") return reject(405,"input")
      if (req.headers.get("content-type")?.split(";")[0].toLowerCase() !== "application/json")
        return reject(400,"input")
      if (Number(req.headers.get("content-length") || 0) > maxBytes) return reject(413,"input")
      const data = await readBody(req)
      if (!data || ![...privateOps, ...publicOps].includes(data.op)) return reject(400,"input")
      // This is not Supabase Auth. The identity service verifies the opaque session
      // against its private session table on every protected operation.
      if (privateOps.includes(data.op) && (typeof data.session !== "string" ||
          !/^[a-zA-Z0-9_-]{43}$/.test(data.session))) return reject(401,"expired")
      if (!(await admit(data.op))) return reject(429,"slow")
      payload = JSON.stringify(data)
    }
    client = Deno.createHttpClient({caCerts:[certificate]})
    const upstreamResponse = await fetch(upstream + (status ? "status" : "account"), {
      client, method: req.method, body: payload, redirect: "error", signal: AbortSignal.timeout(10500),
      headers: {"Content-Type":"application/json"},
    })
    if (upstreamResponse.status === 429) return reject(429,"slow")
    const body = await upstreamResponse.json()
    if (typeof body?.ok !== "boolean") return reject(503,"busy")
    return Response.json(body, {status: upstreamResponse.status, headers})
  } catch {
    // Never log account traffic or upstream error bodies.
    return reject(503, "busy")
  } finally {
    client?.close()
  }
})
