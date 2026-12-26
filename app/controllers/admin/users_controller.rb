class Admin::UsersController < ApplicationController
  include AdminAuthentication

  before_action :set_user, only: [ :show, :edit, :update, :confirm, :assign_role, :remove_role ]

  def index
    @users = User.includes(:roles)

    if params[:search].present?
      search_term = "%#{params[:search].downcase}%"
      @users = @users.where(
        "LOWER(name) LIKE ? OR LOWER(email_address) LIKE ? OR LOWER(display_name) LIKE ?",
        search_term, search_term, search_term
      )
    end

    if params[:role].present? && params[:role] != "all"
      @users = @users.joins(:roles).where(roles: { name: params[:role] })
    end

    @users = @users.order(:name)
    @total_users = User.count
  end

  def show
  end

  def edit
  end

  def update
    if @user.update(user_params)
      redirect_to admin_user_path(@user), notice: "User was successfully updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end


  def confirm
    @user.confirm!
    redirect_to admin_user_path(@user), notice: "#{@user.name}'s email has been confirmed."
  end

  def assign_role
    @role = Role.find(params[:role_id])

    unless @user.roles.include?(@role)
      @user.roles << @role
      redirect_to admin_user_path(@user), notice: "#{@role.name} role assigned to #{@user.name}."
    else
      redirect_to admin_user_path(@user), alert: "#{@user.name} already has the #{@role.name} role."
    end
  end

  def remove_role
    @role = Role.find(params[:role_id])

    if @user == Current.user && @role.name == "Administrator"
      redirect_to admin_user_path(@user), alert: "You cannot remove your own Administrator role."
      return
    end

    @user.roles.delete(@role)
    redirect_to admin_user_path(@user), notice: "#{@role.name} role removed from #{@user.name}."
  end

  def kit_sync
    KitSyncJob.perform_later
    redirect_to admin_users_path, notice: "Kit newsletter sync has been enqueued."
  end

  def import
    if params[:file].respond_to?(:path)
      created = 0
      skipped = 0
      errors = 0
      CSV.foreach(params[:file], headers: true) do |row|
        unless row["email_address"].present? && row["name"].present?
          puts "Could not import user - #{row}"
          errors += 1
          next
        end

        user = User.create({
            email_address: row["email_address"],
            name: row["name"],
            display_name: row["display_name"],
            password: SecureRandom.hex(12)
          })

        if user.persisted?
          created += 1
        else
          skipped += 1
        end
      end
      redirect_to admin_users_path, notice: "#{created} users created (#{skipped} skipped, #{errors} errors)."
    else
      redirect_to admin_users_path, alert: "No file selected/uploaded."
    end
  end

  def download_template
    send_data User.csv_template, filename: "user_template.csv", type: "text/csv; charset=utf-8"
  end

  private

  def set_user
    @user = User.find(params[:id])
  end

  def user_params
    params.require(:user).permit(:name, :email_address, :display_name, :emoji)
  end
end
