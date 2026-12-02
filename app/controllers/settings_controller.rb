# The signed-in user's own settings: name and language.
class SettingsController < ApplicationController
  def edit
    @user = Current.user
  end

  def update
    @user = Current.user
    if update_and_audit
      # The flash is already in the newly saved language; the next request picks the preference up.
      redirect_to edit_settings_path(locale: nil), notice: t(".updated", locale: @user.locale || I18n.locale)
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private
    def update_and_audit
      User.transaction do
        @user.update(settings_params) &&
          AuditEvent.record("user.settings_updated", subject: @user, metadata: @user.saved_changes.slice("name", "locale"))
      end
    end

    def settings_params
      params.expect(user: [ :name, :locale ])
    end
end
