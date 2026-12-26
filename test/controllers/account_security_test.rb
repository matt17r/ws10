require "test_helper"

class AccountSecurityTest < ActionDispatch::IntegrationTest
  test "changing password without ticking the change password box is ignored" do
    user = users(:one)
    sign_in_as(user)

    patch user_url, params: { user: profile_attributes(user).merge(password: "attacker-password", password_confirmation: "attacker-password") }

    assert user.reload.authenticate("password")
  end

  test "another account's credentials do not authorise a password change" do
    user, other = users(:one), users(:two)
    other.update!(password: "other-password")
    sign_in_as(user)

    patch user_url, params: {
      change_password: "1",
      user: profile_attributes(user).merge(email_address: other.email_address, current_password: "other-password",
                                           password: "new-password", password_confirmation: "new-password")
    }

    assert_response :unprocessable_entity
    assert user.reload.authenticate("password")
  end

  test "changing email address requires the current password" do
    user = users(:one)
    original_email = user.email_address
    sign_in_as(user)

    patch user_url, params: { user: profile_attributes(user).merge(email_address: "attacker@example.com") }

    assert_response :unprocessable_entity
    assert_equal original_email, user.reload.email_address
  end

  test "email address can be changed with the current password" do
    user = users(:one)
    sign_in_as(user)

    patch user_url, params: { user: profile_attributes(user).merge(email_address: "new@example.com", current_password: "password") }

    assert_redirected_to user_path
    assert_equal "new@example.com", user.reload.email_address
  end

  test "other profile details can be changed without the current password" do
    user = users(:one)
    sign_in_as(user)

    patch user_url, params: { user: profile_attributes(user).merge(display_name: "Renamed") }

    assert_redirected_to user_path
    assert_equal "Renamed", user.reload.display_name
  end

  test "changing password signs out other sessions but keeps this one" do
    user = users(:one)
    other_session = user.sessions.create!
    sign_in_as(user)

    patch user_url, params: {
      change_password: "1",
      user: profile_attributes(user).merge(current_password: "password", password: "new-password", password_confirmation: "new-password")
    }

    assert_not Session.exists?(other_session.id)
    get user_url
    assert_response :success
  end

  test "resetting password signs out every session" do
    user = users(:one)
    user.sessions.create!

    patch edit_password_url(user.password_reset_token), params: { password: "new-password", password_confirmation: "new-password" }

    assert_redirected_to sign_in_path
    assert_empty user.sessions.reload
  end

  test "resetting password without a new password is rejected" do
    user = users(:one)
    token = user.password_reset_token

    patch edit_password_url(token)

    assert_redirected_to edit_password_path(token)
  end

  test "confirmation link only signs in once" do
    user = users(:one)
    user.update!(confirmed_at: nil)
    token = user.expiring_token
    get confirm_email_url(token: token)
    delete sign_out_url

    get confirm_email_url(token: token)

    assert_redirected_to root_path
    assert_equal "Invalid or expired confirmation link", flash[:alert]
  end

  test "resending confirmation when signed out redirects to sign in" do
    post resend_confirmation_url

    assert_redirected_to sign_in_path
  end

  test "rate limited sign in redirects to the sign in page" do
    with_rate_limit_exceeded(SessionsController) do
      post sign_in_url, params: { email_address: users(:one).email_address, password: "wrong" }
    end

    assert_redirected_to sign_in_url
  end

  test "password reset requests are rate limited" do
    with_rate_limit_exceeded(PasswordsController) do
      assert_no_enqueued_emails { post forgot_password_url, params: { email_address: users(:one).email_address } }
    end

    assert_redirected_to forgot_password_url
  end

  test "registrations are rate limited" do
    with_rate_limit_exceeded(RegistrationsController) do
      assert_no_difference "User.count" do
        post sign_up_url, params: { user: { name: "A", display_name: "A", email_address: "a@example.com", password: "long-password" } }
      end
    end

    assert_redirected_to root_url
  end

  test "finish token guesses are rate limited" do
    with_rate_limit_exceeded(FinishPositionsController) do
      get claim_finish_token_url("0000", "001")
    end

    assert_response :too_many_requests
  end

  test "direct uploads are not available" do
    assert_no_difference "ActiveStorage::Blob.count" do
      post "/rails/active_storage/direct_uploads", params: { blob: { filename: "a.txt", byte_size: 1, checksum: "x", content_type: "text/plain" } }, as: :json
    end

    assert_response :not_found
  end

  test "finish time import rejects a server file path" do
    user = users(:one)
    user.roles << Role.find_or_create_by!(name: "Organiser")
    sign_in_as(user)
    path = Rails.root.join("tmp/not_an_upload.csv")
    path.write("1,20/04/2025 07:35:24,00:35:00\n")

    assert_no_difference "FinishTime.count" do
      post finish_time_import_url, params: { event_id: events(:draft_event).id, file: path.to_s }
    end
  ensure
    path&.delete
  end

  test "skipped result names are escaped in the flash message" do
    user = users(:one)
    user.update!(name: "<ul class='fixed inset-0'>Injected</ul>")
    sign_in_as(user)
    event = events(:draft_event)
    FinishPosition.create!(event: event, user: user)
    event.results.create!(user: user, time: nil)

    post result_link_url, params: { event_id: event.id }

    assert_includes flash[:alert], "&lt;ul"
  end

  private

  def profile_attributes(user)
    user.slice(:name, :display_name, :email_address, :emoji).symbolize_keys
  end

  def with_rate_limit_exceeded(controller)
    store = controller.cache_store
    store.define_singleton_method(:increment) { |*, **| 1_000_000 }
    yield
  ensure
    store.singleton_class.remove_method(:increment)
  end
end
