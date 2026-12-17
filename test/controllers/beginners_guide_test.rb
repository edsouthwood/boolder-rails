require "test_helper"

class BeginnersGuideTest < ActionDispatch::IntegrationTest
  test "the equipment page recommends both Dartmoor guidebooks" do
    get equipment_path
    assert_response :success
    assert_select "h2", text: /A guidebook/
    assert_select "a[href='https://rockfax.com/climbing-guides/books/devon-bouldering/'][rel='noopener']", text: "Devon Bouldering"
    assert_select "a[href='https://climbers-club.co.uk/guidebooks/dartmoor'][rel='noopener']", text: "Dartmoor"
    assert_select "img[src*='guidebooks'][alt*='Devon Bouldering']"
  end

  test "the choose an area page defines easy as below 5 and says nothing of painted circuits" do
    get choose_area_path
    assert_response :success
    assert_match "anything graded below 5", response.body
    assert_no_match(/circuit/i, response.body)
  end
end
