require "application_system_test_case"

class HomeTest < ApplicationSystemTestCase
  test "Stimulus greets and the button toggles the text" do
    visit root_path

    assert_text "Hello from Stimulus."
    click_button "Toggle greeting"

    assert_text "Goodbye from Stimulus."
  end

  test "the Turbo frame loads the about text without a full page load" do
    visit root_path

    click_link "What is this?"

    assert_text "No real search engine is called."
    assert_selector "h1", text: "QueryDock"
  end

  test "switching to Spanish translates the page" do
    visit root_path

    click_link "ES"

    assert_text "Hola desde Stimulus."
  end
end
