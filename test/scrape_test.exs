defmodule PrometheusExometer.ScrapeTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  # Exometer entry whose get_value raises like a probe that doesn't respond,
  # i.e. :exometer_proc.call/2 timing out after 5 seconds
  defmodule TimeoutEntry do
    @moduledoc false
    @behaviour :exometer_entry

    @impl true
    def behaviour, do: :entry
    @impl true
    def new(_name, _type, _options), do: {:ok, nil}
    @impl true
    def delete(_name, _type, _ref), do: :ok
    @impl true
    def get_value(_name, _type, _ref, _datapoints), do: :erlang.error(:timeout)
    @impl true
    def get_datapoints(_name, _type, _ref), do: [:one]
    @impl true
    def update(_name, _value, _type, _ref), do: :ok
    @impl true
    def reset(_name, _type, _ref), do: :ok
    @impl true
    def sample(_name, _type, _ref), do: :ok
    @impl true
    def setopts(_entry, _options, _status), do: :ok
  end

  setup do
    slow = [:scrape_test, :slow]
    ok = [:scrape_test, :ok]
    :ok = :exometer.new(slow, :ad_hoc, module: TimeoutEntry, type: :meter)
    :ok = :exometer.new(ok, :counter, [])
    :ok = :exometer.update(ok, 3)

    on_exit(fn ->
      :exometer.delete(slow)
      :exometer.delete(ok)
    end)
  end

  test "metric whose value times out is skipped, others are still scraped" do
    {output, log} = with_log(fn -> IO.iodata_to_binary(PrometheusExometer.scrape()) end)

    assert output =~ "scrape_test_ok 3\n"
    refute output =~ ~r/^scrape_test_slow /m
    assert log =~ "Skipping metric [:scrape_test, :slow]"
  end
end
