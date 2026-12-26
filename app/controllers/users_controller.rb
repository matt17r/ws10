class UsersController < ApplicationController
  allow_unauthenticated_access only: [ :index, :results ]

  before_action :set_current_user, only: [ :show, :edit, :update, :my_results ]
  before_action :set_user, only: [ :results ]

  def index
    sort_column = params[:sort] || "display_name"
    sort_direction = params[:direction]

    @users = User.with_activity.sorted_by(sort_column, sort_direction)
    @sort_column = sort_column
    @sort_direction = sort_direction
  end

  def show
    @user = User.includes(:badges).find(@user.id)
    @claimed_position = @user.finish_positions
      .joins(:event)
      .where(events: { status: "in_progress" })
      .first

    @event = Event.find_by(status: "in_progress")
    @check_in = @user.check_ins.find_by(event: @event) if @event
  end

  def edit
  end

  def results
    @user = User.includes(user_badges: :badge).find(@user.id)
    @results = @user.results.includes(:event).order(created_at: :desc)
    @volunteers = @user.volunteers.includes(:event).order(created_at: :desc)

    # Precompute first_timer and pb status to avoid N+1 queries
    first_result = @user.results.joins(:event).order("events.number": :asc).first
    @first_timer_result_id = first_result&.id

    # Get all timed results ordered by event number for PB calculation
    timed_results = @user.results.joins(:event).where.not(time: nil).order("events.number": :asc).to_a
    @pb_result_ids = Set.new
    best_time = nil

    timed_results.each do |result|
      if best_time.nil?
        best_time = result.time # First result, do not include in `@pb_result_ids` even though technically it's a PB
      elsif result.time < best_time
        @pb_result_ids << result.id
        best_time = result.time
      end
    end
  end

  def my_results
    redirect_to user_results_path(barcode: @user.barcode_string)
  end

  def update
    @user.assign_attributes(user_params.except(:current_password, :password, :password_confirmation))
    @show_password_fields = params[:change_password].present?

    if (@show_password_fields || @user.email_address_changed?) && !@user.authenticate(user_params[:current_password].to_s)
      @user.errors.add(:current_password, "is incorrect")
      flash.now[:alert] = "Your current password is incorrect."
      return render :edit, status: :unprocessable_entity
    end

    @user.assign_attributes(user_params.slice(:password, :password_confirmation)) if @show_password_fields

    newsletter_opt_in_changed = @user.newsletter_opt_in_changed?
    newsletter_opting_in = @user.newsletter_opt_in?

    if @user.save
      sign_out_other_sessions if @user.saved_change_to_password_digest?
      if newsletter_opt_in_changed
        if newsletter_opting_in
          NewsletterSubscribeJob.perform_later(@user.id)
        else
          NewsletterUnsubscribeJob.perform_later(@user.id)
        end
      end
      redirect_to user_path, notice: "Profile updated"
    else
      flash.now[:alert] = "An error prevented your profile from being saved"
      render :edit, status: :unprocessable_entity
    end
  end

  private

  def sign_out_other_sessions
    @user.sessions.where.not(id: Current.session.id).destroy_all
  end

  def set_current_user
    @user = Current.user
  end

  def user_params
    params.require(:user).permit(:name, :email_address, :display_name, :emoji, :current_password, :password, :password_confirmation, :newsletter_opt_in)
  end

  def set_user
    # Extract ID from barcode (e.g., "A000001" -> 1)
    if params[:barcode] =~ /\AA(\d+)\z/
      user_id = $1.to_i
      @user = User.find(user_id)
    else
      raise ActiveRecord::RecordNotFound
    end
  end
end
