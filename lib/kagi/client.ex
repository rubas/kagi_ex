defmodule Kagi.Client do
  @moduledoc """
  Reusable configuration for Kagi requests.

  A client stores the configured session token and request options. Building a
  client performs no network I/O.

  The session token and `:req_options` are redacted from `inspect/1` output so
  crash reports and logs do not leak credentials, cookies, or proxy auth
  headers. `Map.from_struct/1` and `inspect(client, structs: false)` still
  expose the raw values.

  ## Fields

    * `:session_token` - Kagi session token string.
    * `:req_options` - keyword list merged into each `Req` request. Accepts
      `Req` options and `CloakedReq` adapter options such as `:impersonate`.

  Requests follow no redirects and retry nothing by default; re-enable either
  with `redirect: true` or `retry: :safe_transient` in `:req_options`. The
  session cookie goes only to `https://kagi.com`, also on a followed redirect.

  Set timeouts with `:receive_timeout` and `connect_options: [timeout: ms]`.
  `:request_timeout` has no effect, because only the Finch adapter of `Req`
  reads it.
  """

  alias Kagi.Error

  @typedoc "A configured Kagi client."
  @type t :: %__MODULE__{
          session_token: String.t(),
          req_options: keyword()
        }

  @derive {Inspect, except: [:session_token, :req_options]}
  defstruct [:session_token, req_options: []]

  @doc """
  Builds a `%Kagi.Client{}` from application config.

  Reads `:session_token` and `:req_options` from `:kagi_ex` config. Returns
  `{:error, %Kagi.Error{}}` when the token is missing or `:req_options` is not
  a keyword list.

  ## Examples

      config :kagi_ex, session_token: "abc"
      {:ok, client} = Kagi.Client.new()
      {:error, %Kagi.Error{reason: :missing_session_token}} = Kagi.Client.new()
  """
  @spec new() :: {:ok, t()} | {:error, Error.t()}
  def new do
    with {:ok, session_token} <- Kagi.SessionToken.resolve(),
         {:ok, req_options} <- resolve_req_options() do
      {:ok, %__MODULE__{session_token: session_token, req_options: req_options}}
    end
  end

  @doc """
  Builds a `%Kagi.Client{}` or raises `Kagi.Error`.
  """
  @spec new!() :: t()
  def new! do
    case new() do
      {:ok, client} -> client
      {:error, %Error{} = error} -> raise error
    end
  end

  @spec resolve_req_options() :: {:ok, keyword()} | {:error, Error.t()}
  defp resolve_req_options do
    req_options = Application.get_env(:kagi_ex, :req_options, [])

    if Keyword.keyword?(req_options) do
      {:ok, req_options}
    else
      {:error, Error.new(:invalid_option, "req_options must be a keyword list")}
    end
  end
end
