class AddPlaceholderToBoulders < ActiveRecord::Migration[8.1]
  def change
    # A stand-in outline made from a map pin, not traced yet
    add_column :boulders, :placeholder, :boolean, default: false, null: false
  end
end
