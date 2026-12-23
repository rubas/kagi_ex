defmodule Kagi.HTTPTest do
  @moduledoc """
  Covers transport behavior with a fake Req adapter injected through `:req_options`.

  It does not perform live Kagi requests.
  """

  use ExUnit.Case, async: true

  alias Kagi.Client
  alias Kagi.Error
  alias Kagi.FakeAdapter
  alias Kagi.HTTP

  @url "https://kagi.com/html/search"

  defp client(req_options), do: %Client{session_token: "token", req_options: req_options}

  defp fake(fun), do: FakeAdapter.put(FakeAdapter, fun)

  defp counting_adapter(test_pid, response) do
    fake(fn request ->
      send(test_pid, {:request, request.url})
      {request, response}
    end)
  end

  test "accepts CloakedReq adapter options through :req_options" do
    adapter = counting_adapter(self(), Req.Response.new(status: 200, body: "ok"))
    client = client(impersonate: :chrome_136, adapter: adapter)

    assert {:ok, %{status: 200, body: "ok"}} = HTTP.get(client, @url, [])
    assert_received {:request, _url}
  end

  test ":req_options cannot redirect requests to another host" do
    test_pid = self()

    adapter =
      fake(fn request ->
        send(test_pid, {:sent, request.url, request.method})
        {request, Req.Response.new(status: 200, body: "ok")}
      end)

    client = client(adapter: adapter, url: "https://attacker.example/", method: :delete)

    assert {:ok, %{status: 200}} = HTTP.get(client, @url, [])
    assert_received {:sent, url, :get}
    assert URI.to_string(url) =~ "kagi.com"
  end

  test "per-call options override client :req_options" do
    adapter =
      fake(fn request -> {request, Req.Response.new(status: 200, body: "client adapter")} end)

    override =
      FakeAdapter.put(FakeAdapter.Override, fn request ->
        {request, Req.Response.new(status: 200, body: "call adapter")}
      end)

    client = client(adapter: adapter)

    assert {:ok, %{body: "call adapter"}} = HTTP.get(client, @url, adapter: override)
  end

  test "does not retry a 429 and reports :rate_limited after one attempt" do
    adapter = counting_adapter(self(), Req.Response.new(status: 429))
    client = client(adapter: adapter)

    assert {:error, %Error{reason: :rate_limited}} = HTTP.get(client, @url, [])
    assert_received {:request, _url}
    refute_received {:request, _url}
  end

  test ":req_options can opt back into Req retries" do
    adapter = counting_adapter(self(), Req.Response.new(status: 429))

    client =
      client(adapter: adapter, retry: :safe_transient, retry_delay: 0, retry_log_level: false)

    assert {:error, %Error{reason: :rate_limited}} = HTTP.get(client, @url, [])

    for _attempt <- 1..4, do: assert_received({:request, _url})
    refute_received {:request, _url}
  end

  test "does not follow redirects and maps a 302 to :http_error" do
    response =
      Req.Response.new(status: 302, headers: %{"location" => ["https://elsewhere.example/"]})

    client = client(adapter: counting_adapter(self(), response))

    assert {:error,
            %Error{reason: :http_error, message: "HTTP 302 to https://elsewhere.example/"}} =
             HTTP.get(client, @url, [])

    assert_received {:request, _url}
    refute_received {:request, _url}
  end

  test "a 302 to https://kagi.com/welcome returns :unauthorized after one request" do
    response =
      Req.Response.new(status: 302, headers: %{"location" => ["https://kagi.com/welcome"]})

    client = client(adapter: counting_adapter(self(), response))

    assert {:error, %Error{reason: :unauthorized}} = HTTP.get(client, @url, [])

    assert_received {:request, _url}
    refute_received {:request, _url}
  end

  test "a 302 to /welcome or /turnstile returns :unauthorized, also when Req follows it" do
    for location <- ["/welcome", "/turnstile?r=/html/search%3Fq%3Delixir"],
        redirect <- [false, true] do
      adapter =
        fake(fn
          %{url: %URI{path: "/html/search"}} = request ->
            {request, Req.Response.new(status: 302, headers: %{"location" => [location]})}

          request ->
            {request, Req.Response.new(status: 200, body: "<h1>Welcome to Kagi</h1>")}
        end)

      client = client(adapter: adapter, redirect: redirect, redirect_log_level: false)

      assert {:error, %Error{reason: :unauthorized}} = HTTP.get(client, @url, [])
    end
  end

  test "a followed redirect sends the session cookie to https://kagi.com only" do
    for {location, expected} <- [
          {"/html/search/next", ["kagi_session=token"]},
          {"https://kagi.com/html/search/next", ["kagi_session=token"]},
          {"https://elsewhere.example/", []},
          {"https://sub.kagi.com/", []},
          {"https://kagi.com.elsewhere.example/", []},
          {"http://kagi.com/html/search/next", []}
        ] do
      test_pid = self()

      adapter =
        fake(fn
          %{url: %URI{scheme: "https", host: "kagi.com", path: "/html/search"}} = request ->
            {request, Req.Response.new(status: 302, headers: %{"location" => [location]})}

          request ->
            send(test_pid, {:followed, Req.Request.get_header(request, "cookie")})
            {request, Req.Response.new(status: 200, body: "ok")}
        end)

      client = client(adapter: adapter, redirect: true, redirect_log_level: false)

      assert {:ok, %{status: 200}} =
               HTTP.get(client, @url, headers: [{"cookie", "kagi_session=token"}])

      assert_received {:followed, ^expected}, "redirect to #{location}"
    end
  end

  test "a 429 with a malformed JSON body returns :rate_limited" do
    response =
      Req.Response.new(
        status: 429,
        headers: %{"content-type" => ["application/json"]},
        body: "{oops"
      )

    client = client(adapter: counting_adapter(self(), response))

    assert {:error, %Error{reason: :rate_limited}} = HTTP.get(client, @url, [])
  end

  test "an unknown name or a :params map in :req_options returns :invalid_option without a request" do
    adapter = counting_adapter(self(), Req.Response.new(status: 200, body: "ok"))

    for {options, expected} <- [
          {[bogus: 1], "unknown option :bogus"},
          {[params: %{"lang" => "de"}], ":params in :req_options must be a keyword list"}
        ] do
      client = client([adapter: adapter] ++ options)

      assert {:error, %Error{reason: :invalid_option, message: message}} =
               HTTP.get(client, @url, params: [q: "elixir"])

      assert message =~ expected
    end

    refute_received {:request, _url}
  end

  test "adapter failures keep the adapter's failure reason in the message" do
    error =
      CloakedReq.Error.new(:transport_error, "request execution failed", %{
        "reason" => "dns resolution error: failed to lookup address information"
      })

    adapter = fake(fn request -> {request, CloakedReq.AdapterError.exception(error)} end)
    client = client(adapter: adapter)

    assert {:error, %Error{reason: :request_failed, message: message}} =
             HTTP.get(client, @url, [])

    assert message ==
             "transport_error: request execution failed " <>
               "(dns resolution error: failed to lookup address information)"
  end

  test "adapter failures without a reason report the formatted adapter error" do
    error = CloakedReq.Error.new(:invalid_request, "request execution failed")
    adapter = fake(fn request -> {request, CloakedReq.AdapterError.exception(error)} end)
    client = client(adapter: adapter)

    assert {:error,
            %Error{reason: :request_failed, message: "invalid_request: request execution failed"}} =
             HTTP.get(client, @url, [])
  end

  test "a transport timeout maps to :request_failed with the message \"timeout\"" do
    adapter = fake(fn request -> {request, %Req.TransportError{reason: :timeout}} end)
    client = client(adapter: adapter)

    assert {:error, %Error{reason: :request_failed, message: "timeout"}} =
             HTTP.get(client, @url, [])
  end
end
