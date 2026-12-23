defmodule Kagi.SearchTest do
  @moduledoc """
  Covers parsing Kagi HTML search fixtures and validating important search option contracts.

  It does not perform live Kagi requests. Fixtures are simplified copies of the HTML shapes parsed by the Rust
  implementation this library ports.
  """

  use ExUnit.Case, async: true

  alias Kagi.Error
  alias Kagi.Search

  test "parses standard results fixture" do
    html = File.read!("test/fixtures/search/basic.html")

    assert {:ok, output} = Search.parse(html, 2)
    assert [first, second] = output.results
    assert first.title == "Example One"
    assert first.url == "https://example.com/1"
    assert first.snippet == "First result description."
    assert second.title == "Example Two"
    assert output.related == ["related term one", "related term two"]
  end

  test "keeps interleaved standard and grouped results in document order" do
    html = File.read!("test/fixtures/search/grouped.html")

    assert {:ok, output} = Search.parse(html, 10)

    assert Enum.map(output.results, & &1.url) == [
             "https://grouped.com/1",
             "https://standard.com/1",
             "https://grouped.com/2",
             "https://grouped.com/3",
             "https://standard.com/2"
           ]

    assert hd(output.results).title == "Grouped One"
    assert hd(output.results).snippet == "Grouped description one."
  end

  test "applies :limit across result kinds without dropping higher-ranked rows" do
    html = File.read!("test/fixtures/search/grouped.html")

    assert {:ok, output} = Search.parse(html, 3)

    assert Enum.map(output.results, & &1.url) == [
             "https://grouped.com/1",
             "https://standard.com/1",
             "https://grouped.com/2"
           ]
  end

  test "detects CAPTCHA fixture" do
    html = File.read!("test/fixtures/search/captcha.html")

    assert {:error, %Error{reason: :blocked, message: message}} = Search.parse(html, 10)
    assert message =~ "CAPTCHA"
  end

  test "rejects 200 responses without recognizable search structure" do
    html = "<html><body><h1>Maintenance</h1><p>Be right back.</p></body></html>"

    assert {:error, %Error{reason: :parse_error, message: message}} = Search.parse(html, 10)
    assert message =~ "no recognizable results structure"
  end

  test "returns an empty result for a zero-result page, also when the query names a CAPTCHA" do
    for name <- ["zero-results.html", "zero-results-captcha-query.html"] do
      html = File.read!("test/fixtures/search/#{name}")

      assert {:ok, %Search{results: [], related: []}} = Search.parse(html, 10)
    end
  end

  test "parses a result page that mentions a CAPTCHA at every limit" do
    html = File.read!("test/fixtures/search/captcha-query.html")

    assert {:ok, %Search{results: [%{title: "How to solve a CAPTCHA"}]}} = Search.parse(html, 10)
    assert {:ok, %Search{results: []}} = Search.parse(html, 0)
  end

  test "reports result cards it cannot read as :parse_error" do
    html = File.read!("test/fixtures/search/unreadable.html")

    assert {:error, %Error{reason: :parse_error, message: message}} = Search.parse(html, 10)
    assert message =~ "no readable title link"
  end

  test "rejects the sign-in page" do
    html = File.read!("test/fixtures/search/welcome.html")

    assert {:error, %Error{reason: :parse_error}} = Search.parse(html, 10)
  end

  test "rejects incompatible time and date range options before network requests" do
    client = %Kagi.Client{session_token: "token"}

    assert {:error, %Error{reason: :invalid_option, message: message}} =
             Kagi.search(client, "rust", time: :week, from: "2026-03-01")

    assert message =~ ":time"
  end

  test "rejects nil, negative, and non-integer :limit before any network call" do
    test_pid = self()

    adapter =
      Kagi.FakeAdapter.put(Kagi.FakeAdapter, fn request ->
        send(test_pid, :network)

        {request,
         Req.Response.new(status: 200, body: ~s(<div class="_0_main-search-results"></div>))}
      end)

    client = %Kagi.Client{session_token: "token", req_options: [adapter: adapter]}

    for limit <- [nil, -1, "5"] do
      assert {:error, %Error{reason: :invalid_option, message: message}} =
               Kagi.search(client, "elixir", limit: limit)

      assert message =~ ":limit"
    end

    refute_received :network
  end

  @spec client_capturing_url(pid()) :: Kagi.Client.t()
  defp client_capturing_url(test_pid) do
    adapter =
      Kagi.FakeAdapter.put(Kagi.FakeAdapter, fn request ->
        send(test_pid, {:network, request.url})

        {request,
         Req.Response.new(status: 200, body: ~s(<div class="_0_main-search-results"></div>))}
      end)

    %Kagi.Client{session_token: "token", req_options: [adapter: adapter]}
  end

  test "rejects a :site, :filetype, or :region that is not a non-empty string before any request" do
    client = client_capturing_url(self())

    for key <- [:site, :filetype, :region], value <- [%{a: 1}, 42, ""] do
      assert {:error, %Error{reason: :invalid_option, message: message}} =
               Kagi.search(client, "elixir", [{key, value}])

      assert message =~ ":#{key} must be a non-empty string, got: #{inspect(value)}"
    end

    refute_received {:network, _url}
  end

  test "rejects a :verbatim that is not a boolean" do
    client = client_capturing_url(self())

    for value <- ["false", 1] do
      assert {:error, %Error{reason: :invalid_option, message: message}} =
               Kagi.search(client, "elixir", verbatim: value)

      assert message =~ ":verbatim must be a boolean"
    end

    refute_received {:network, _url}
  end

  test "rejects :from with a trailing newline, an impossible date 2024-13-45, and a range where :from is after :to" do
    client = client_capturing_url(self())

    for options <- [[from: "2024-01-01\n"], [from: "2024-13-45"], [to: ~D[2024-01-01]]] do
      assert {:error, %Error{reason: :invalid_option, message: message}} =
               Kagi.search(client, "elixir", options)

      assert message =~ "must be a YYYY-MM-DD date"
    end

    assert {:error, %Error{reason: :invalid_option, message: ":from must not be after :to"}} =
             Kagi.search(client, "elixir", from: "2025-01-01", to: "2024-01-01")

    refute_received {:network, _url}
  end

  test "accepts a valid :from/:to range and sends from_date and to_date unchanged" do
    client = client_capturing_url(self())

    assert {:ok, %Search{}} =
             Kagi.search(client, "elixir", from: "2024-01-01", to: "2024-01-01", verbatim: true)

    assert_received {:network, url}

    assert %{"from_date" => "2024-01-01", "to_date" => "2024-01-01", "verbatim" => "1"} =
             URI.decode_query(url.query)
  end

  test "rejects queries that are not strings or lists of strings" do
    client = %Kagi.Client{session_token: "token"}

    for query <- [~c"elixir", [limit: 5], ["elixir", :req], ["elixir" | "req"], 42] do
      assert {:error, %Error{reason: :invalid_option, message: message}} =
               Kagi.search(client, query)

      assert message =~ "query must be a string or a list of strings"
    end
  end
end
