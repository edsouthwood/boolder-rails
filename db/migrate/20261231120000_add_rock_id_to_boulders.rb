class AddRockIdToBoulders < ActiveRecord::Migration[8.1]
  # Outlines sharing a rock_id are faces of one rock, drawn joined up on the public map
  def change
    add_column :boulders, :rock_id, :uuid
    add_index :boulders, :rock_id, where: "rock_id IS NOT NULL"
  end
end
