# A key the browser makes once per report, so a retried send (offline_reports.js) whose
# first reply was lost doesn't save or email the same report twice.
class AddClientKeyToContributions < ActiveRecord::Migration[8.1]
  def change
    add_column :contributions, :client_key, :string
    add_index :contributions, :client_key, unique: true, where: "client_key IS NOT NULL"
  end
end
