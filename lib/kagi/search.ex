defmodule Kagi.Search do
  @moduledoc """
  Search response returned by `Kagi.search/1..3`.

  Contains parsed result rows and related-search suggestions.

  ## Fields

    * `:results` - search result rows, truncated to the requested `:limit`.
    * `:related` - related-search suggestions; empty when Kagi returns none.
  """

  alias Kagi.Client
  alias Kagi.Error
  alias Kagi.HTTP
  alias Kagi.Query
  alias Kagi.SearchResult

  @typedoc "Search lens passed via the `:lens` option."
  @type lens :: :default | :programming | :forums | :pdfs | :non_commercial | :world_news

  @typedoc "Result ordering passed via the `:sort` option."
  @type sort :: :recency | :website | :ad_trackers

  @typedoc "Relative time window passed via the `:time` option."
  @type time_range :: :day | :week | :month | :year

  @typedoc "A parsed Kagi search response."
  @type t :: %__MODULE__{results: [SearchResult.t()], related: [String.t()]}

  defstruct results: [], related: []

  @url "https://kagi.com/html/search"
  @result_selector ".search-result, .sr-group .__srgi"
  @shell_selector "._0_main-search-results, .footer-search-results"

  @doc false
  @spec request(Client.t(), String.t() | [String.t()], keyword()) ::
          {:ok, t()} | {:error, Error.t()}
  def request(%Client{} = client, query, options) when is_list(options) do
    with {:ok, params} <- query_params(query, options),
         {:ok, limit} <- Query.limit(options),
         {:ok, %{body: html}} <-
           HTTP.get(client, @url,
             params: params,
             headers: [{"cookie", "kagi_session=#{client.session_token}"}]
           ) do
      parse(html, limit)
    end
  end

  @doc false
  @spec parse(String.t(), non_neg_integer()) :: {:ok, t()} | {:error, Error.t()}
  def parse(html, limit) when is_binary(html) and is_integer(limit) and limit >= 0 do
    document = LazyHTML.from_document(html)
    cards = LazyHTML.query(document, @result_selector)
    results = cards |> Stream.flat_map(&parse_result/1) |> Enum.take(limit)

    # An empty result counts only on a page with the search shell. A CAPTCHA or
    # sign-in page has no shell, and new markup drops the shell or leaves cards
    # that parse_result/1 cannot read.
    cond do
      results == [] and not shell?(document) ->
        {:error, unknown_page_error(html)}

      results == [] and limit > 0 and not Enum.empty?(cards) ->
        {:error, Error.new(:parse_error, "search result cards had no readable title link")}

      true ->
        {:ok, %__MODULE__{results: results, related: parse_related(document)}}
    end
  end

  @spec query_params(String.t() | [String.t()], keyword()) ::
          {:ok, keyword()} | {:error, Error.t()}
  defp query_params(query, options) do
    with {:ok, options} <- validate_options(options),
         {:ok, query} <- build_query(query, options) do
      params = [
        {:plain, :r, options[:region]},
        {:mapped, :l, options[:lens], &lens_value/1},
        {:mapped, :order, options[:sort], &sort_value/1},
        {:mapped, :dr, options[:time], &time_value/1},
        {:plain, :from_date, options[:from]},
        {:plain, :to_date, options[:to]},
        {:plain, :verbatim, if(options[:verbatim], do: "1")}
      ]

      Enum.reduce_while(params, {:ok, [q: query]}, &put_query_param/2)
    end
  end

  @spec validate_options(keyword()) :: {:ok, keyword()} | {:error, Error.t()}
  defp validate_options(options) do
    with :ok <- validate_string(:site, options[:site]),
         :ok <- validate_string(:filetype, options[:filetype]),
         :ok <- validate_string(:region, options[:region]),
         :ok <- validate_verbatim(options[:verbatim]),
         :ok <- validate_time_range(options),
         {:ok, from} <- parse_date(:from, options[:from]),
         {:ok, to} <- parse_date(:to, options[:to]),
         :ok <- validate_date_order(from, to) do
      {:ok, options}
    end
  end

  @spec validate_string(:site | :filetype | :region, term()) :: :ok | {:error, Error.t()}
  defp validate_string(_key, nil), do: :ok
  defp validate_string(_key, value) when is_binary(value) and value != "", do: :ok

  defp validate_string(key, value) do
    {:error,
     Error.new(:invalid_option, ":#{key} must be a non-empty string, got: #{inspect(value)}")}
  end

  @spec validate_verbatim(term()) :: :ok | {:error, Error.t()}
  defp validate_verbatim(value) when is_nil(value) or is_boolean(value), do: :ok

  defp validate_verbatim(value) do
    {:error, Error.new(:invalid_option, ":verbatim must be a boolean, got: #{inspect(value)}")}
  end

  @spec validate_time_range(keyword()) :: :ok | {:error, Error.t()}
  defp validate_time_range(options) do
    if options[:time] && (options[:from] || options[:to]) do
      {:error, Error.new(:invalid_option, ":time cannot be combined with :from or :to")}
    else
      :ok
    end
  end

  @spec parse_date(:from | :to, term()) :: {:ok, Date.t() | nil} | {:error, Error.t()}
  defp parse_date(_key, nil), do: {:ok, nil}

  defp parse_date(key, value) do
    with true <- is_binary(value),
         {:ok, date} <- Date.from_iso8601(value) do
      {:ok, date}
    else
      _invalid ->
        {:error,
         Error.new(:invalid_option, ":#{key} must be a YYYY-MM-DD date, got: #{inspect(value)}")}
    end
  end

  @spec validate_date_order(Date.t() | nil, Date.t() | nil) :: :ok | {:error, Error.t()}
  defp validate_date_order(%Date{} = from, %Date{} = to) do
    if Date.compare(from, to) == :gt do
      {:error, Error.new(:invalid_option, ":from must not be after :to")}
    else
      :ok
    end
  end

  defp validate_date_order(_from, _to), do: :ok

  @spec build_query(String.t() | [String.t()], keyword()) ::
          {:ok, String.t()} | {:error, Error.t()}
  defp build_query(query, options) do
    with {:ok, query} <- Query.normalize(query) do
      if query == "" do
        {:error, Error.new(:invalid_option, "query must not be empty")}
      else
        query
        |> append_filter("site", options[:site])
        |> append_filter("filetype", options[:filetype])
        |> then(&{:ok, &1})
      end
    end
  end

  @spec append_filter(String.t(), String.t(), String.t() | nil) :: String.t()
  defp append_filter(query, _name, nil), do: query
  defp append_filter(query, name, value), do: query <> " #{name}:#{value}"

  @spec put_query_param(tuple(), {:ok, keyword()}) ::
          {:cont, {:ok, keyword()}} | {:halt, {:error, Error.t()}}
  defp put_query_param({:plain, _key, nil}, {:ok, params}), do: {:cont, {:ok, params}}

  defp put_query_param({:plain, key, value}, {:ok, params}),
    do: {:cont, {:ok, Keyword.put(params, key, value)}}

  defp put_query_param({:mapped, _key, nil, _mapper}, {:ok, params}), do: {:cont, {:ok, params}}

  defp put_query_param({:mapped, key, value, mapper}, {:ok, params}) do
    case mapper.(value) do
      {:ok, api_value} -> {:cont, {:ok, Keyword.put(params, key, api_value)}}
      {:error, %Error{} = error} -> {:halt, {:error, error}}
    end
  end

  @spec lens_value(term()) :: {:ok, String.t()} | {:error, Error.t()}
  defp lens_value(:default), do: {:ok, "0"}
  defp lens_value(:programming), do: {:ok, "1"}
  defp lens_value(:forums), do: {:ok, "2"}
  defp lens_value(:pdfs), do: {:ok, "3"}
  defp lens_value(:non_commercial), do: {:ok, "4"}
  defp lens_value(:world_news), do: {:ok, "5"}

  defp lens_value(value) do
    {:error, Error.new(:invalid_option, "invalid lens: #{inspect(value)}")}
  end

  @spec sort_value(term()) :: {:ok, String.t()} | {:error, Error.t()}
  defp sort_value(:recency), do: {:ok, "2"}
  defp sort_value(:website), do: {:ok, "3"}
  defp sort_value(:ad_trackers), do: {:ok, "4"}

  defp sort_value(value) do
    {:error, Error.new(:invalid_option, "invalid sort: #{inspect(value)}")}
  end

  @spec time_value(term()) :: {:ok, String.t()} | {:error, Error.t()}
  defp time_value(:day), do: {:ok, "1"}
  defp time_value(:week), do: {:ok, "2"}
  defp time_value(:month), do: {:ok, "3"}
  defp time_value(:year), do: {:ok, "4"}

  defp time_value(value) do
    {:error, Error.new(:invalid_option, "invalid time: #{inspect(value)}")}
  end

  @spec shell?(LazyHTML.t()) :: boolean()
  defp shell?(document), do: document |> LazyHTML.query(@shell_selector) |> Enum.any?()

  # Kagi echoes the query into a result page, so these words only name the error
  # of a page without the search shell.
  @spec unknown_page_error(String.t()) :: Error.t()
  defp unknown_page_error(html) do
    if challenge?(html) do
      Error.new(:blocked, "Blocked by CAPTCHA/challenge")
    else
      Error.new(:parse_error, "search response had no recognizable results structure")
    end
  end

  @spec challenge?(String.t()) :: boolean()
  defp challenge?(html) do
    html
    |> String.downcase(:ascii)
    |> String.contains?(["cf-challenge", "captcha", "challenge-platform", "just a moment"])
  end

  # Standard rows link via a.__sri_title_link, grouped rows via .__srgi-title a;
  # one selector covers both, so rows need no classification.
  @link_selector ".__sri_title_link, .__srgi-title a"

  @spec parse_result(LazyHTML.t()) :: [SearchResult.t()]
  defp parse_result(element) do
    with link when link != nil <- element |> LazyHTML.query(@link_selector) |> Enum.at(0),
         [url | _] <- LazyHTML.attribute(link, "href") do
      [
        %SearchResult{
          url: url,
          title: link |> LazyHTML.text() |> String.trim(),
          snippet: element |> LazyHTML.query(".__sri-desc") |> LazyHTML.text() |> String.trim()
        }
      ]
    else
      _value -> []
    end
  end

  @spec parse_related(LazyHTML.t()) :: [String.t()]
  defp parse_related(document) do
    document
    |> LazyHTML.query(".related-searches a span")
    |> Enum.map(fn element -> element |> LazyHTML.text() |> String.trim() end)
    |> Enum.reject(&(&1 == ""))
  end
end
