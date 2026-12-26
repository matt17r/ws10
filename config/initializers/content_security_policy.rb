Rails.application.configure do
  config.content_security_policy do |policy|
    policy.object_src      :none
    policy.base_uri        :self
    policy.frame_ancestors :self
  end
end
