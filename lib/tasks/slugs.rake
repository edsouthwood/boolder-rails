namespace :slugs do
  # Crags and groups whose address didn't match the usual style (words split by dashes)
  TIDY_AREA_SLUGS = {
    "belltor" => "bell-tor", "blackhillboulders" => "black-hill-boulders", "downtor" => "down-tor",
    "harttor" => "hart-tor", "hedge_down_tor" => "hedge-down-tor", "hollowtor" => "hollow-tor",
    "houndtor" => "hound-tor", "leighontor" => "leighon-tor", "meltor" => "mel-tor",
    "rippontor" => "rippon-tor", "saddletor" => "saddle-tor", "toptor" => "top-tor",
    "wraycleave" => "wray-cleave", "yartor" => "yar-tor"
  }.freeze
  TIDY_GROUP_SLUGS = { "haytor-dowwm" => "haytor-down" }.freeze
  # Renamed in November 2026, before old addresses were kept
  EARLIER_AREA_SLUGS = {
    "Bearacleave" => "bearacleave", "Smallacomberocks" => "smallacombe-rocks", "HolwellTor" => "holwell-tor"
  }.freeze

  desc "Rename untidy crag and group slugs; old links redirect and admin access follows. Dry run unless APPLY=1; AUDIT_AS=name for the audit log"
  task tidy: :environment do
    apply = ENV["APPLY"] == "1"
    problems = []

    renames = [ [ Area, TIDY_AREA_SLUGS ], [ Cluster, TIDY_GROUP_SLUGS ] ].flat_map do |model, slugs|
      slugs.filter_map do |old, new|
        record = model.find_by(slug: old)
        next puts("  skip    #{old}: no #{model.name.downcase} has it") unless record

        record.slug = new
        problems << "#{old} -> #{new}: #{record.errors.full_messages.to_sentence}" unless record.valid?
        [ record, old, new ]
      end
    end

    renames.each do |record, old, new|
      kind = record.is_a?(Cluster) ? "group" : "crag"
      note = " (unpublished)" if record.is_a?(Area) && !record.published
      puts "  rename  #{kind} #{record.name}#{note}: #{old} -> #{new}"
      next unless record.is_a?(Area)

      names = AdminAccount.where("? = ANY(area_slugs)", old).order(:username).pluck(:username)
      puts "            admin access moves for #{names.to_sentence}" if names.any?
    end

    earlier = EARLIER_AREA_SLUGS.filter_map { |old, new| (area = Area.find_by(slug: new)) && [ area, old ] }
    earlier.each { |area, old| puts "  link    #{old} -> #{area.slug} (renamed earlier)" }

    # The credentials list is only the way back in when no account can sign in, and can't be
    # changed from here
    Hash(Rails.application.credentials.admin_accounts).each do |username, config|
      stale = config.is_a?(Hash) ? Array(config.with_indifferent_access[:areas]).map(&:to_s) & renames.map(&:second) : []
      puts "  note    credentials login #{username} still lists #{stale.to_sentence}" if stale.any?
    end

    abort "Nothing changed:\n  #{problems.join("\n  ")}" if problems.any?

    if apply
      Audited.audit_class.as_user(ENV.fetch("AUDIT_AS", "slugs:tidy")) do
        ApplicationRecord.transaction do
          renames.each { |record, _, _| record.save! }
          earlier.each { |area, old| OldSlug.find_or_create_by!(slug: old) { |link| link.record = area } }
        end
      end
    end
    puts "#{apply ? "Renamed" : "Would rename"} #{renames.size}.#{" Run with APPLY=1 to save." unless apply}"
  end
end
