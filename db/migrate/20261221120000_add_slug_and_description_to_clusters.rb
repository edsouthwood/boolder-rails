# Clusters (left over from the Fontainebleau app, unused until now) become crag groups:
# several crags shown together under one name, e.g. Bovey Woods, each keeping its own page
class AddSlugAndDescriptionToClusters < ActiveRecord::Migration[8.1]
  def change
    add_column :clusters, :slug, :string
    add_column :clusters, :description, :text
    add_index :clusters, :slug, unique: true
    add_index :areas, :cluster_id
  end
end
