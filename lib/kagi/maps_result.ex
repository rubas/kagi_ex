defmodule Kagi.MapsResult do
  @moduledoc """
  A single Kagi Maps point-of-interest result.

  Returned in `Kagi.Maps.results`. Most fields are optional because Kagi Maps
  providers return different metadata.

  ## Fields

    * `:name` - place name; `nil` when Kagi returns none.
    * `:address` - street address.
    * `:coordinates` - `Kagi.MapsResult.Coordinates` with latitude/longitude;
      `nil` when Kagi returns none or a value that is not a number.
    * `:phone` - phone number in international format.
    * `:url` - website URL.
    * `:source` - upstream provider name.
    * `:id` - Kagi or upstream provider identifier.
    * `:rating` - average rating.
    * `:review_count` - number of reviews backing `:rating`.
    * `:price` - price level such as `"$$"`, or an amount such as `"€20–60"`.
    * `:distance` - distance from `:ll`, when supplied.
    * `:hours_now` - open/closed indicator string.
    * `:types` - category tags.
    * `:links` - provider-specific links payload.
    * `:images` - image references payload.
  """

  alias Kagi.MapsResult.Coordinates

  @typedoc "A single Maps point of interest."
  @type t :: %__MODULE__{
          name: String.t() | nil,
          address: String.t() | nil,
          coordinates: Coordinates.t() | nil,
          phone: String.t() | nil,
          url: String.t() | nil,
          source: String.t() | nil,
          id: String.t() | nil,
          rating: float() | nil,
          review_count: non_neg_integer() | nil,
          price: String.t() | nil,
          distance: float() | nil,
          hours_now: String.t() | nil,
          types: [String.t()] | nil,
          links: term() | nil,
          images: term() | nil
        }

  defstruct [
    :name,
    :address,
    :coordinates,
    :phone,
    :url,
    :source,
    :id,
    :rating,
    :review_count,
    :price,
    :distance,
    :hours_now,
    :types,
    :links,
    :images
  ]
end
