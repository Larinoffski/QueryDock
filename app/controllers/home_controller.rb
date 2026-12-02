class HomeController < ApplicationController
  allow_unauthenticated_access

  # Signed-in users land on their dashboard.
  def index
    redirect_to dashboard_path if authenticated?
  end

  def about
  end
end
