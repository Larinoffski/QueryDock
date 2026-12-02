require "test_helper"
require "rake"

class SsoTaskTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("sso:verify_domain")
    Rake::Task["sso:verify_domain"].reenable
  end

  def run_task(org)
    ENV["ORG"] = org
    capture_io { Rake::Task["sso:verify_domain"].invoke }
  ensure
    ENV.delete("ORG")
  end

  test "verifies the domain and audits it" do
    connection = sso_connections(:acme)
    connection.update_columns(verified_at: nil)
    out, = run_task("acme")

    assert_includes out, "acme.test"
    assert_predicate connection.reload, :verified?
    assert_equal "sso.domain_verified", AuditEvent.where(organization: organizations(:acme)).order(:id).last.action
  end

  test "aborts without ORG or without a connection" do
    assert_raises(SystemExit) { run_task(nil) }
    Rake::Task["sso:verify_domain"].reenable

    assert_raises(SystemExit) { run_task("initech") }
  end
end
