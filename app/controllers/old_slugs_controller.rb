# Links to a renamed crag or crag group: the same page at its address now. The routes only
# send old slugs here (see OldSlug).
class OldSlugsController < ApplicationController
  def show
    record = OldSlug.visible_record(params[:slug])
    return render_404 unless record

    # Browsers keep a 301 for ever unless told otherwise, and would loop if a crag were
    # renamed back
    expires_in 1.hour
    # Only the slug changes: the rest of the path and the query string stay as they came
    redirect_to request.fullpath.sub(%r{\A#{Regexp.escape(params[:prefix])}/[^/?]+}) { "#{params[:prefix]}/#{record.to_param}" },
                status: :moved_permanently
  end
end
