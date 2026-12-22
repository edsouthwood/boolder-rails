class CreateOldSlugs < ActiveRecord::Migration[8.1]
  def change
    create_table :old_slugs do |t|
      t.string :slug, null: false, index: { unique: true }
      t.references :record, polymorphic: true, null: false
      t.datetime :created_at, null: false
    end
  end
end
