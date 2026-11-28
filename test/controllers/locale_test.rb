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
end
