require "test_helper"
require "puma/configuration"

class PumaBindingTest < ActiveSupport::TestCase
  test "production listens on loopback addresses only" do
    assert_equal [ "tcp://localhost:3010" ], puma_binds("RAILS_ENV" => "production", "PORT" => "3010")
  end

  test "development keeps the default binding that puma-dev and bin/dev rely on" do
    binds = puma_binds("RAILS_ENV" => "development", "PORT" => "3010")

    assert_equal [ 3010 ], binds.map { URI(_1).port }
    assert_not_includes binds.map { URI(_1).host }, "localhost"
  end

  private

  def puma_binds(environment)
    original = ENV.to_h
    ENV.update(environment)
    configuration = Puma::Configuration.new(config_files: [ Rails.root.join("config/puma.rb").to_s ])
    configuration.load
    configuration.clamp
    configuration.final_options[:binds]
  ensure
    ENV.replace(original)
  end
end
