defmodule Kagi.HTTP do
  @moduledoc false

  alias Kagi.Client
  alias Kagi.Error

  @type response :: %{status: pos_integer(), body: binary()}

  @spec get(Client.t(), String.t(), keyword()) :: {:ok, response()} | {:error, Error.t()}
  def get(%Client{} = client, url, options) when is_binary(url) and is_list(options) do
    with {:ok, request} <- build_request(client, url, options) do
      case Req.run(request) do
        {request, %Req.Response{} = response} -> handle_response(response, request.url)
        {_request, exception} -> {:error, request_error(exception)}
      end
    end
  end

  # Redirects and retries are off by default: the session cookie must never
  # follow a cross-host redirect, and a 429 must not trigger hidden follow-up
  # requests. Both can be re-enabled per client via :req_options. The endpoint
  # URL and method merge last so configuration can never redirect a request
  # (and its session cookie) to another host. The body stays undecoded, because
  # Req decodes before the status is checked, and malformed JSON would hide it.
  @spec build_request(Client.t(), String.t(), keyword()) ::
          {:ok, Req.Request.t()} | {:error, Error.t()}
  defp build_request(%Client{req_options: req_options}, url, options) do
    if req_options |> Keyword.get_values(:params) |> Enum.all?(&Keyword.keyword?/1) do
      request =
        [redirect: false, retry: false]
        |> Req.new()
        |> CloakedReq.attach()
        |> Req.merge(req_options)
        |> Req.merge(options)
        |> Req.merge(url: url, method: :get, decode_body: false)

      {:ok, request}
    else
      {:error, Error.new(:invalid_option, ":params in :req_options must be a keyword list")}
    end
  rescue
    # Req raises on an option name it does not know.
    error in ArgumentError ->
      {:error, Error.new(:invalid_option, "invalid :req_options: #{Exception.message(error)}")}
  end

  @spec request_error(Exception.t()) :: Error.t()
  defp request_error(
         %CloakedReq.AdapterError{error: %CloakedReq.Error{details: %{"reason" => reason}}} =
           exception
       )
       when is_binary(reason) do
    Error.new(:request_failed, "#{Exception.message(exception)} (#{reason})")
  end

  defp request_error(exception), do: Error.new(:request_failed, Exception.message(exception))

  @spec handle_response(Req.Response.t(), URI.t()) :: {:ok, response()} | {:error, Error.t()}
  defp handle_response(%Req.Response{status: status}, _url) when status in [401, 403] do
    {:error, unauthorized()}
  end

  defp handle_response(%Req.Response{status: 429}, _url),
    do: {:error, Error.new(:rate_limited, "rate limited")}

  defp handle_response(%Req.Response{status: status, body: body}, url) when status in 200..299 do
    if signed_out?(url), do: {:error, unauthorized()}, else: {:ok, %{status: status, body: body}}
  end

  defp handle_response(%Req.Response{status: status} = response, url) when status in 300..399 do
    case Req.Response.get_header(response, "location") do
      [location | _] ->
        target = URI.merge(url, location)

        if signed_out?(target),
          do: {:error, unauthorized()},
          else: {:error, Error.new(:http_error, "HTTP #{status} to #{target}")}

      [] ->
        {:error, Error.new(:http_error, "HTTP #{status}")}
    end
  end

  defp handle_response(%Req.Response{status: status}, _url),
    do: {:error, Error.new(:http_error, "HTTP #{status}")}

  # Kagi answers a search without a valid session with a redirect to its
  # sign-up page or its Turnstile check, not with a 401.
  @spec signed_out?(URI.t()) :: boolean()
  defp signed_out?(%URI{host: "kagi.com", path: path}), do: path in ["/welcome", "/turnstile"]
  defp signed_out?(_url), do: false

  @spec unauthorized() :: Error.t()
  defp unauthorized, do: Error.new(:unauthorized, "invalid or expired session token")
end
