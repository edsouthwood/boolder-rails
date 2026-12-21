class AddPathToPoiRoutes < ActiveRecord::Migration[8.1]
  # A suggested walk from the parking to the crag, drawn or uploaded as GPX by an admin
  def change
    add_column :poi_routes, :path, :line_string, geographic: true, srid: 4326
  end
end
