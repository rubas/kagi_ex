# Changelog

All notable changes to this project will be documented in this file.

The format is based on Keep a Changelog and this project follows Semantic Versioning.

## [0.4.3] - 23.12.2026

### Security

- The client now sends your session cookie only to `https://kagi.com`, even
  on redirects. Before, with `redirect: true` in `:req_options`, the client
  sent the cookie to another site when Kagi redirected you there, for example
  on a bang search such as `!w elixir`. If you used `redirect: true`, sign
  out of that Kagi session and replace the session token with a new one. The
  other site may have your old token. The default `redirect: false` was
  unaffected.

## [0.4.2] - 23.12.2026

### Fixed

- `Kagi.search/1..3` returns `{:ok, %Kagi.Search{results: []}}` for a page on
  which Kagi found nothing. Before, it returned `:parse_error`, or `:blocked`
  when the query contained a word such as `captcha`.
- `Kagi.search/1..3` returns `:parse_error` when Kagi returns result cards
  that the parser cannot read. Before, it returned an empty success.
- A search without a valid session returns `:unauthorized` again. Kagi now
  redirects it to its Turnstile check, which gave `:http_error`. This also
  works with `redirect: true` in `:req_options`, which gave `:parse_error`.
- `Kagi.maps/1..3` with `sort: :price` puts symbol levels and amounts on one
  scale, for example `"$$"`, `"€20–60"`, `"$$$"`, `"€100+"`. Before, it
  compared the length of the text, so `"€100+"` came before `"€20–60"`.
- `Kagi.maps/1..3` with `sort: :relevance, order: :asc` reverses the order of
  Kagi. Before, `:order` had no effect there.
- `coordinates` of a `%Kagi.MapsResult{}` is `nil` when Kagi returns a latitude
  or longitude that is not a number, and a `name` that is not a string is
  `nil`. The types now allow `nil` for both.
- A response with malformed JSON keeps its reason: `:rate_limited` for a 429,
  and `:parse_error` for a successful maps response. Before, both returned
  `:request_failed`.
- An option name in `:req_options` that `Req` does not know, and `:params` that
  are not a keyword list, return `:invalid_option`. Before, the call raised.

### Changed

- A custom `:adapter` in `:req_options`, such as a test double, must return the
  body of a maps response as JSON text. A decoded map no longer works.
- CI uses OTP 29.2 (was 29.1.3), which fixes GHSA-c27v-55x7-wfvf in `public_key` and six other OTP advisories.
- The README names the timeouts that work: `:receive_timeout` and
  `connect_options: [timeout: ms]` in `:req_options`. `:request_timeout` has
  no effect.

### Security

- `inspect(%Kagi.Client{})` no longer prints `:req_options`, which can hold
  cookies, `:auth` values and proxy credentials. Before, they could reach
  crash reports and logs.
- Mint before 1.12.0 has CVE-2026-144982 and five other advisories, and hpax
  before 1.1.1 has three. Kagi requests do not use them, but both come in
  through `req`. Update them in your own lock file, as this release does.

## [0.4.1] - 12.11.2026

### Fixed

- A request that Kagi redirects to its sign-up page, because the session token
  is invalid or expired, now returns `%Kagi.Error{reason: :unauthorized}`.
  Before, `Kagi.search/1..3` returned `:http_error` with `"HTTP 302"`.
  Another redirect stays `:http_error`, and its message now names the target,
  for example `"HTTP 302 to https://elsewhere.example/"`.
- `Kagi.search/1..3` and `Kagi.summarize/1..3` return
  `{:error, %Kagi.Error{reason: :invalid_option}}` before any request for an
  option of the wrong type. Before, a map in `:site`, `:filetype`, `:region`,
  or `:lang` raised `Protocol.UndefinedError`, and any truthy `:verbatim`, such
  as `"false"`, turned verbatim on.
- `:from` and `:to` must now be real `YYYY-MM-DD` dates, and `:from` must not
  be after `:to`. Before, `"2024-13-45"` and a date with a trailing newline
  went to Kagi.

### Changed

- Tests and docs now build with `cloaked_req` 0.8.1, `lazy_html` 0.1.14, and
  `dialyxir` 1.4.9. The requirements in `mix.exs` stay the same.
- CI now uses Elixir 1.20.5 (was 1.20.4) and OTP 29.1.2 (was 29.1.1).

## [0.4.0] - 23.09.2026

### Changed

- `cloaked_req` must now be 0.7 (`~> 0.7`, was `~> 0.6`). If your application
  also lists `cloaked_req`, move it to 0.7. This is a breaking change.
- A timeout, a refused connection, or a closed connection now returns
  `%Kagi.Error{reason: :request_failed}` with the message `"timeout"`,
  `"connection refused"`, or `"socket closed"`. This also applies to a timeout
  or a closed connection while the response body streams in. If you match on
  the old message text, update the match.
- An invalid request header in `:req_options` now gives a `:request_failed`
  message that starts with `"invalid_request: invalid request"`. Before, it
  started with `"transport_error: request execution failed"`.
- `connect_options: [proxy_headers: ...]` in `:req_options` must now be a list
  of `{name, value}` pairs. A map now returns
  `%Kagi.Error{reason: :request_failed}` and sends no request. Change
  `%{"proxy-authorization" => auth}` to `[{"proxy-authorization", auth}]`.
- If you pass `:cookie_jar` through `:req_options`, the jar no longer adds
  cookies to Kagi requests, because the session cookie header wins. Before, a
  request carried two `Cookie` headers.
- The receive timeout is no longer a total deadline. It bounds the wait for
  the response headers, then each wait for the next body chunk. This applies
  to the `:timeout` option of `Kagi.summarize/1..3`, to `receive_timeout` in
  `:req_options`, and to the 15 second adapter default for search and maps.
- With `retry: :safe_transient` in `:req_options`, a timeout, a refused
  connection, and a closed connection now retry.
- A native panic in the adapter now gives the message
  `"nif_panic: request task panicked (<panic text>)"`.
- The invalid search `:limit` message now ends with `, got: <value>`, the same
  as maps.
- Update `dialyxir` to 1.4.8, `ex_doc` to 0.40.4, and `ex_slop` to 0.4.5 (dev
  tools only).
- CI now uses Elixir 1.20.4 (was 1.20.3) and OTP 29.1.1 (was 29.0.5).

### Fixed

- `kagi_ex` now loads on Linux with glibc 2.34 or newer, for example Debian 12,
  Ubuntu 22.04, and RHEL 9. With 0.3.0, the x86_64 Linux NIF of `cloaked_req`
  0.6.0 needed glibc 2.38.
- `Kagi.search/1..3` with `limit: nil` returns
  `{:error, %Kagi.Error{reason: :invalid_option}}` before any request. Before,
  it sent the request and then raised `FunctionClauseError`.
- `Kagi.summarize/1..3` returns `{:ok, _}` or `{:error, %Kagi.Error{}}` for
  unexpected nested JSON shapes in the summarizer response. Before, an
  `output_data` that was a string, number, boolean, or array raised, even when
  `md` held a valid summary. Now that summary returns. An error `reply` that
  is not a string now gives `"Summarizer error: Unknown error"`. Before, an
  object `reply` raised.

### Security

- Mint 1.9.3 has CVE-2026-82672, CVE-2026-82728, and CVE-2026-82729. Kagi
  requests do not use Mint, but Mint comes in through `req`. Update Mint to
  1.10.1 in your own lock file, as this release does.

## [0.3.0] - 28.08.2026

### Changed

- `req` must now be 0.7 (`~> 0.7`, was `~> 0.5 or ~> 0.6`). `cloaked_req` must
  now be 0.6 (`~> 0.6`, was `~> 0.5.1`). `cloaked_req` 0.6.0 needs `req` 0.7,
  and it dropped `req` 0.5 and `req` 0.6. Move your application to `req` 0.7
  first. This is a breaking change.
- An impersonated request now sends the profile `user-agent`. Before, it sent
  `user-agent: req/<version>` next to the profile `sec-ch-ua`. A detector can
  find this pair. It also now sends the profile `accept-encoding`. The fix
  comes from `cloaked_req` 0.6.0.
- The impersonation headers changed for each profile. The header set and the
  header order are different. Test again each profile that you tuned against a
  detector.
- The `cloaked_req` cookie jar changed. A host-only cookie no longer goes to a
  subdomain. `Max-Age` now expires a cookie. The `cookie` header now has a
  stable order. An `http://` origin can no longer set a `Secure` cookie. This
  applies only if you pass `:cookie_jar` through `:req_options`. `kagi_ex`
  sends the session cookie as a header, thus its own requests do not change.
- Update `ex_slop` to 0.4.4 and `styler` to 1.12.2 (dev and test only).
- CI now uses Elixir 1.20.3 (was 1.20.2) and OTP 29.0.5 (was 29.0.3).

## [0.2.0] - 11.06.2026

### Added

- `:timeout` option for `Kagi.summarize/1..3`, the total request timeout in
  milliseconds. Precedence: per-call `:timeout`, then the client's
  `req_options[:receive_timeout]`, then the summarizer default of 60 seconds.
- `req` 0.6 support: the requirement is now `~> 0.5 or ~> 0.6`, and
  `cloaked_req` 0.4.2 carries the matching adapter support.
- `:invalid_session_token` error reason: tokens with characters that cannot
  appear in a cookie value (a pasted `Cookie` header, for example) are rejected
  before any request instead of being sent raw.

### Fixed

- `inspect(%Kagi.Client{})` no longer prints the session token; the field is
  redacted from the derived `Inspect` implementation.
- Search results keep Kagi's ranking: grouped and standard rows are parsed in
  one document-order pass, so `:limit` no longer drops grouped results that
  Kagi ranks near the top.
- Search queries that are not strings or lists of strings (charlists, keyword
  lists) return `:invalid_option` instead of being mangled or raising.
- `CloakedReq` adapter options (`:impersonate`, `:cookie_jar`, ...) passed via
  `:req_options` no longer raise `ArgumentError`; the adapter is attached
  before the configured options are merged.
- Maps results with drifting scalar types (numeric `price`, string `rating`,
  ...) normalize to `nil` instead of crashing `sort: :price` with a
  `FunctionClauseError`; integer ratings and distances convert to floats.
- Maps `:limit` is validated before the HTTP request, matching search, so an
  invalid value no longer burns an authenticated request.
- A `pois` value that is not an array of objects returns a descriptive
  `:parse_error` instead of raising.
- Maps and search parse errors no longer embed whole response payloads in the
  error message; inspected values are bounded.
- Maps queries that are not strings or lists of strings (charlists, keyword
  lists) return `:invalid_option` instead of being mangled or raising.

### Changed

- Challenge detection runs only when a page has no recognizable results and no
  longer downcases the whole HTML body on the happy path.
- Requests no longer follow redirects, so the session cookie cannot travel to
  another host. Re-enable with `redirect: true` in `:req_options`. The
  endpoint URL and method are pinned after configuration merging, so
  `:req_options` can never point a request at another host.
- Requests no longer retry transient HTTP errors behind the caller's back; a
  429 returns `:rate_limited` after a single attempt. Re-enable with
  `retry: :safe_transient` in `:req_options`.
- Transport failures now include the adapter's failure reason (timeout, DNS,
  TLS, ...) in the `:request_failed` error message.
- Summarizer requests default to a 60-second timeout instead of inheriting the
  adapter's 15-second total request timeout, which failed long summaries.
- Summarizer-reported failures (`"state": "error"` payloads and empty
  summaries) return the new `:summarizer_error` reason instead of
  `:parse_error`, so callers can tell an unfetchable URL from a client parsing
  bug. Code matching on `:parse_error` for these cases must be updated.

## [0.1.1] - 23.05.2026

### Changed

- Update `cloaked_req` to `~> 0.4.0`, which runs native HTTP requests on the shared Tokio runtime, aborts in-flight requests when the caller exits, and honours Req `connect_options` for proxy configuration.

## [0.1.0] - 17.05.2026

### Added

- Typed `Kagi.search/2`, `Kagi.search/3`, `Kagi.summarize/2`, and `Kagi.summarize/3` APIs.
- Typed `Kagi.maps/2` and `Kagi.maps/3` API with `%Kagi.Maps{}`, `%Kagi.MapsResult{}`, and `%Kagi.MapsResult.Coordinates{}` structs.
- Client-side maps sorting by `:relevance`, `:rating`, `:distance`, or `:price` with sensible default orders.
- Reusable `%Kagi.Client{}` with configurable session token resolution.
- `Req` transport by default and explicit `CloakedReq` transport support.
- Search, summarizer, and maps parsers ported from the Rust `kagi` CLI.
- Release, CI, and package documentation matching the companion Elixir libraries.
