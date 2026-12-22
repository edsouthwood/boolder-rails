class CreateArticles < ActiveRecord::Migration[8.1]
  def change
    create_table :articles do |t|
      t.string :title
      t.string :summary
      t.text :intro
      t.text :closing
      t.string :writer_name, null: false
      t.string :writer_bio
      t.string :writer_email
      t.text :writer_note
      t.text :moderator_note
      t.string :state, null: false, default: "draft"
      t.string :slug
      t.string :token, null: false
      t.datetime :link_disabled_at
      t.datetime :rights_confirmed_at
      t.datetime :submitted_at
      t.datetime :published_at
      t.string :reviewed_by
      t.timestamps
    end
    add_index :articles, :state
    add_index :articles, :slug, unique: true
    add_index :articles, :token, unique: true

    create_table :article_entries do |t|
      t.references :article, null: false, foreign_key: true, index: false
      # Null once the problem has been deleted: the writer's words are kept
      t.references :problem, foreign_key: { on_delete: :nullify }
      t.integer :position, null: false
      t.text :reason
      t.string :caption
      t.string :photo_credit
      t.timestamps
    end
    add_index :article_entries, [ :article_id, :problem_id ], unique: true
  end
end
