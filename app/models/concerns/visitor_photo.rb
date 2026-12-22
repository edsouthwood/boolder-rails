# A photo uploaded by someone without an admin login: only bounded, real image types, and
# only ever shown as a variant, which strips the EXIF (GPS, camera details).
module VisitorPhoto
  extend ActiveSupport::Concern

  CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze
  MAX_SIZE = 15.megabytes

  class_methods do
    def has_visitor_photo(name)
      has_one_attached name do |attachable|
        attachable.variant :thumb, resize_to_fill: [ 300, 225 ], saver: { quality: 60, strip: true }
        attachable.variant :large, resize_to_limit: [ 1600, 1600 ], saver: { quality: 70, strip: true }
      end
      validate -> { visitor_photo_is_reasonable(name) }, if: -> { attachment_changes.key?(name.to_s) }
    end
  end

  private

  def visitor_photo_is_reasonable(name)
    photo = public_send(name)
    return unless photo.attached?

    errors.add(name, "must be a JPEG, PNG or WebP image") unless CONTENT_TYPES.include?(photo.content_type)
    errors.add(name, "must be under #{MAX_SIZE / 1.megabyte} MB") if photo.byte_size > MAX_SIZE
  end
end
