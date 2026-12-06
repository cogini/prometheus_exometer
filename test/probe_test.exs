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
  end
end
