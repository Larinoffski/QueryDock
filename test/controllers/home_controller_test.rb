require "test_helper"

class HomeControllerTest < ActionDispatch::IntegrationTest
  test "root renders the home page" do
    get root_path

    assert_response :success
    assert_select "h1", text: /QueryDock/
    assert_select "html[lang=en]"
  end

  test "home page wires the Stimulus controller" do
    get root_path

    assert_select "[data-controller='hello']"
    assert_select "[data-hello-target='output']"
  end

  test "home page links to the about text inside a Turbo frame" do
    get root_path

    assert_select "turbo-frame#about"
    assert_select "a[href='#{about_path}']"
  end

  test "about renders inside the Turbo frame" do
    get about_path, headers: { "Turbo-Frame" => "about" }

    assert_response :success
    assert_select "turbo-frame#about"
  end

  test "health check answers 200" do
    get rails_health_check_path

    assert_response :success
  end

  test "responses carry a nonce-based content security policy" do
    get root_path

    policy = response.headers["Content-Security-Policy"]
    nonce = css_nonce(policy, "script-src")

    assert_match(/default-src 'self'/, policy)
    assert_select "script[nonce='#{nonce}']"
  end

  private
    def css_nonce(policy, directive)
      policy[/#{directive}[^;]*'nonce-([^']+)'/, 1]
    end
end
