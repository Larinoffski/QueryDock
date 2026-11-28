require "test_helper"
require "rake"

class ApiKeysTaskTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("api_keys:create")
    Rake::Task["api_keys:create"].reenable
  end

  def run_task(**env)
    previous = ENV.to_h.slice(*env.keys.map(&:to_s))
    env.each { |key, value| ENV[key.to_s] = value }
    capture_io { Rake::Task["api_keys:create"].invoke }
  ensure
    env.each_key { |key| ENV.delete(key.to_s) }
    previous.each { |key, value| ENV[key] = value }
  end

  test "creates a key for the organization and prints the plaintext once" do
    out, err = run_task(ORG: "acme", NAME: "Deploy")

    key = organizations(:acme).api_keys.find_by!(name: "Deploy")

    assert_equal key, ApiKey.authenticate(out.strip)
    assert_includes err, key.prefix
    assert_equal "api_key.created", AuditEvent.where(subject: key).last.action
  end

  test "defaults the name" do
    run_task(ORG: "globex")

    assert organizations(:globex).api_keys.exists?(name: "CLI key")
  end

  test "aborts without ORG or with an unknown organization" do
    assert_raises(SystemExit) { run_task }
    Rake::Task["api_keys:create"].reenable

    assert_raises(SystemExit) { run_task(ORG: "nope") }
  end
end
