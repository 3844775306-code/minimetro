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

// Public, application-specific reader key. It grants no other scope and is not a
// Supabase credential. Treat all responses as public regardless of this check.
const reader = "rw_dispatch_v1_lCLck44R2OOXLLyj5L4AYbCp0W8"

Deno.serve(async (req: Request) => {
  const origin = req.headers.get("origin") || ""
  const headers = new Headers({
    "Cache-Control": "no-store", "Vary": "Origin", "X-Content-Type-Options": "nosniff",
  })
  const reject = (status: number) => Response.json({error: "unavailable"}, {status, headers})
  if (origin && origin !== site && !local.test(origin)) return reject(403)
  if (origin) {
    headers.set("Access-Control-Allow-Origin", origin)
    headers.set("Access-Control-Allow-Methods", "GET, OPTIONS")
    headers.set("Access-Control-Allow-Headers", "x-railweft-reader, content-type")
    headers.set("Access-Control-Max-Age", "300")
  }
  const url = new URL(req.url)
  if (url.search || !url.pathname.endsWith("/railweft-dispatch")) return reject(404)
  if (req.method === "OPTIONS") return new Response(null, {status: 204, headers})
  if (req.method !== "GET") return reject(405)
  if (req.headers.get("x-railweft-reader") !== reader) return reject(401)
  let client: Deno.HttpClient | undefined
  try {
    client = Deno.createHttpClient({caCerts: [certificate]})
    const reply = await fetch(upstream + "dispatch", {
      client, method: "GET", redirect: "error", signal: AbortSignal.timeout(6000),
    })
    if (!reply.ok) return reject(reply.status === 429 ? 429 : 503)
    const board = await reply.json()
    if (board?.schema !== 1 || !Number.isInteger(board.now) ||
        !("notice" in board && "event" in board) ||
        Object.keys(board).some(k => !["schema", "now", "notice", "event",
          "platforms", "min_version", "percent"].includes(k))) return reject(503)
    return Response.json(board, {headers})
  } catch {
    return reject(503)
  } finally {
    client?.close()
  }
})
