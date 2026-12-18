# The running code's git revision, for anything that should change with each deploy (the
# service worker's version label). Production runs from a git checkout, so git answers;
# GIT_REVISION in the environment overrides it. Idea from bldr's AppRevision.
module AppRevision
  def self.current
    @current ||= detect
  end

  def self.detect
    revision = ENV["GIT_REVISION"].presence ||
      IO.popen([ "git", "-C", Rails.root.to_s, "rev-parse", "HEAD" ], err: File::NULL, &:read).strip.presence
    revision ? revision[0, 8] : "unknown"
  rescue SystemCallError
    "unknown"
  end
end
