require "test_helper"

class SecurityValidationsTest < ActiveSupport::TestCase
  test "password must be at least 8 characters" do
    user = users(:one)
    user.password = "short"

    assert_not user.valid?
    assert user.errors[:password].any?
  end

  test "event links must be web addresses" do
    %i[facebook_url strava_url].each do |attribute|
      event = events(:one)
      event[attribute] = "javascript:alert(1)//http://example.com"

      assert_not event.valid?, "#{attribute} accepted a javascript URL"
    end
  end

  test "location links must be web addresses" do
    %i[google_maps_url apple_maps_url strava_route_url].each do |attribute|
      location = locations(:bungarribee)
      location[attribute] = "javascript:alert(1)//http://example.com"

      assert_not location.valid?, "#{attribute} accepted a javascript URL"
    end
  end
end
