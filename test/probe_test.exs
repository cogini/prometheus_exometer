defmodule PrometheusExometer.ProbeTest do
  use ExUnit.Case, async: true

  describe "prometheus_histogram" do
    test "sum accumulates float values without rounding" do
      name = [:probe_test, :histogram_float]
      :ok = :exometer.new(name, :prometheus_histogram, [])

      for v <- [0.25, 0.5, 1.75], do: :ok = :exometer.update(name, v)

      {:ok, data_points} = :exometer.get_value(name)
      assert data_points[:sum] == 2.5
      assert data_points[:count] == 3
      assert data_points[:"5000"] == 3
      assert data_points[:"+Inf"] == 3
    end

    test "reset clears sum" do
      name = [:probe_test, :histogram_reset]
      :ok = :exometer.new(name, :prometheus_histogram, [])

      :ok = :exometer.update(name, 0.5)
      :ok = :exometer.reset(name)

      {:ok, data_points} = :exometer.get_value(name)
      assert data_points[:sum] == 0
      assert data_points[:count] == 0
    end

    test "does not create an internal histogram" do
      name = [:probe_test, :histogram_no_internal]
      :ok = :exometer.new(name, :prometheus_histogram, [])
      :ok = :exometer.update(name, 7000)

      # probe_init and update run asynchronously in the probe process; a call waits for them
      {:ok, data_points} = :exometer.get_value(name)
      assert data_points[:count] == 1
      assert :exometer.info(name ++ [:internal]) == :undefined
    end

    test "scrape output has buckets, sum and count for parent and labeled child" do
      name = [:probe_test, :histogram_scrape]
      child = name ++ [:"kind=\"a\""]

      :ok =
        :exometer.new(name, :prometheus_histogram,
          prometheus: %{description: "test", export_buckets: true, buckets: [10, 100]}
        )

      for v <- [5, 50, 500], do: :ok = :exometer.update(name, v)
      # probe_init, which registers the template for labeled children, runs
      # asynchronously in the probe process; a call waits for it
      {:ok, _} = :exometer.get_value(name)
      :ok = :exometer.update_or_create(child, 50)

      output = IO.iodata_to_binary(PrometheusExometer.scrape())

      expected = """
      # HELP probe_test_histogram_scrape test
      # TYPE probe_test_histogram_scrape histogram
      probe_test_histogram_scrape{le="10"} 1
      probe_test_histogram_scrape{le="100"} 2
      probe_test_histogram_scrape{le="+Inf"} 3
      probe_test_histogram_scrape_sum 555
      probe_test_histogram_scrape_count 3
      probe_test_histogram_scrape{kind="a",le="10"} 0
      probe_test_histogram_scrape{kind="a",le="100"} 1
      probe_test_histogram_scrape{kind="a",le="+Inf"} 1
      probe_test_histogram_scrape_sum{kind="a"} 50
      probe_test_histogram_scrape_count{kind="a"} 1
      """

      assert output =~ expected
    end
  end

  describe "prometheus_summary" do
    test "sum accumulates float values without rounding" do
      name = [:probe_test, :summary_float]
      :ok = :exometer.new(name, :prometheus_summary, [])

      for v <- [0.1, 0.2, 0.3], do: :ok = :exometer.update(name, v)

      {:ok, data_points} = :exometer.get_value(name)
      assert_in_delta data_points[:sum], 0.6, 1.0e-9
      assert data_points[:count] == 3
    end

    test "reset clears sum" do
      name = [:probe_test, :summary_reset]
      :ok = :exometer.new(name, :prometheus_summary, [])

      :ok = :exometer.update(name, 0.5)
      :ok = :exometer.reset(name)

      {:ok, data_points} = :exometer.get_value(name)
      assert data_points[:sum] == 0
      assert data_points[:count] == 0
    end

    test "does not create an internal histogram" do
      name = [:probe_test, :summary_no_internal]
      :ok = :exometer.new(name, :prometheus_summary, [])
      :ok = :exometer.update(name, 7000)

      # probe_init and update run asynchronously in the probe process; a call waits for them
      {:ok, data_points} = :exometer.get_value(name)
      assert data_points[:sum] == 7000
      assert data_points[:count] == 1
      assert :exometer.info(name ++ [:internal]) == :undefined
    end

    test "labeled child is created from the parent's template" do
      name = [:probe_test, :summary_labeled]
      child = name ++ [:"kind=\"a\""]
      :ok = :exometer.new(name, :prometheus_summary, [])

      # probe_init, which registers the template for labeled children, runs
      # asynchronously in the probe process; a call waits for it
      {:ok, _} = :exometer.get_value(name)

      :ok = :exometer.update_or_create(child, 0.5)
      :ok = :exometer.update(child, 1.5)

      assert :exometer.info(child, :type) == :prometheus_summary
      assert :exometer.info(child, :module) == :prometheus_exometer_summary
      {:ok, data_points} = :exometer.get_value(child)
      assert data_points[:sum] == 2.0
      assert data_points[:count] == 2
    end

    test "scrape output has sum and count for parent and labeled child" do
      name = [:probe_test, :summary_scrape]
      child = name ++ [:"kind=\"a\""]
      :ok = :exometer.new(name, :prometheus_summary, prometheus: %{description: "test"})

      for v <- [5, 50], do: :ok = :exometer.update(name, v)
      # probe_init, which registers the template for labeled children, runs
      # asynchronously in the probe process; a call waits for it
      {:ok, _} = :exometer.get_value(name)
      :ok = :exometer.update_or_create(child, 7)
      {:ok, _} = :exometer.get_value(child)

      output = IO.iodata_to_binary(PrometheusExometer.scrape())

      expected = """
      # HELP probe_test_summary_scrape test
      # TYPE probe_test_summary_scrape summary
      probe_test_summary_scrape_sum 55
      probe_test_summary_scrape_count 2
      probe_test_summary_scrape_sum{kind="a"} 7
      probe_test_summary_scrape_count{kind="a"} 1
      """

      assert output =~ expected
    end
  end
end
