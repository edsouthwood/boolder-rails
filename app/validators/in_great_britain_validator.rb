# validates :location, in_great_britain: true
# A blank value passes (use presence for that). See GreatBritain for why and how wide.
class InGreatBritainValidator < ActiveModel::EachValidator
  def validate_each(record, attribute, value)
    return if value.blank?

    message = GreatBritain.problem_with(value)
    record.errors.add(attribute, message) if message
  end
end
