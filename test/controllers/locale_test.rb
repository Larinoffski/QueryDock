require "test_helper"

class LocaleTest < ActionDispatch::IntegrationTest
  test "defaults to English" do
    get root_path

    assert_select "html[lang=en]"
    assert_select "a", text: "What is this?"
  end

  test "params locale selects Spanish and stays in links" do
    get root_path(locale: "es")

    assert_select "html[lang=es]"
    assert_select "a", text: "¿Qué es esto?"
    assert_select "a[href='#{about_path(locale: :es)}']"
  end

  test "Accept-Language selects Spanish without locale in links" do
    get root_path, headers: { "Accept-Language" => "es-MX,es;q=0.9,en;q=0.8" }

    assert_select "html[lang=es]"
    assert_select "a[href='#{about_path}']"
  end

  test "Accept-Language honours q values and skips unavailable languages" do
    get root_path, headers: { "Accept-Language" => "fr,es;q=0.5,en;q=0.9" }

    assert_select "html[lang=en]"
  end

  test "params locale wins over Accept-Language" do
    get root_path(locale: "en"), headers: { "Accept-Language" => "es" }

    assert_select "html[lang=en]"
  end

  test "unknown locale falls back to English" do
    get root_path(locale: "xx")

    assert_select "html[lang=en]"
    assert_select "a[href='#{about_path}']"
  end

  test "locale switcher links both locales" do
    get root_path

    assert_select "nav a", text: "EN"
    assert_select "nav a", text: "ES"
  end

  test "Accept-Language entries with q=0 are ignored" do
    get root_path, headers: { "Accept-Language" => "es;q=0,en" }

    assert_select "html[lang=en]"
  end

  test "Accept-Language entries with a malformed q are ignored" do
    get root_path, headers: { "Accept-Language" => "es;q=abc,en;q=0.1" }

    assert_select "html[lang=en]"
  end

  test "garbage Accept-Language falls back to English" do
    get root_path, headers: { "Accept-Language" => ";;;,,q=,*/*;;=" }

    assert_response :success
    assert_select "html[lang=en]"
  end

  test "locale array param falls back to English" do
    get root_path, params: { locale: [ "es" ] }

    assert_select "html[lang=en]"
  end

  test "locale hash param falls back to English" do
    get root_path, params: { locale: { k: "v" } }

    assert_select "html[lang=en]"
  end

  test "locale param is case-insensitive" do
    get root_path(locale: "ES")

    assert_select "html[lang=es]"
  end

  test "switcher links carry the locale param when none was given" do
    get root_path

    assert_select "nav a[href='#{root_path(locale: :es)}']", text: "ES"
    assert_select "nav a[href='#{root_path(locale: :en)}']", text: "EN"
  end

  test "negotiated locale varies on Accept-Language" do
    get root_path, headers: { "Accept-Language" => "es" }

    assert_includes response.headers["Vary"], "Accept-Language"
  end

  test "locale from params does not vary on Accept-Language" do
    get root_path(locale: "es")

    assert_not_includes response.headers["Vary"].to_s, "Accept-Language"
  end
end
